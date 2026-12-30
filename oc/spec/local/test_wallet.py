"""Tries the real wallet and signing service with the real GDK, without a person or a browser.

See "Wallet test" in oc/spec/README.md for how to run it.

Each run makes a new test user and new wallets, and removes them at the end. GitLab deletes the user in the background,
and then ends its connection at the signing service. ./start.sh has to be running.
"""

import http.cookiejar
import os
import pty
import re
import secrets
import signal
import ssl
import subprocess
import tempfile
import time
import unittest
import warnings
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlencode, urljoin, urlsplit
from urllib.request import HTTPCookieProcessor, HTTPSHandler, build_opener

REPOSITORY = Path(__file__).resolve().parents[3]
GITLAB = os.environ.get("WALLET_TEST_GITLAB", "https://gdk.test:3443").rstrip("/")
# The test creates and deletes users.
LOCAL_HOSTS = {"gdk.test", "localhost", "127.0.0.1", "::1"}
FOLDER = Path(os.environ.get("WALLET_TEST_FOLDER", "")).resolve()
WALLET_PAGE = f"{GITLAB}/-/user_settings/wallet"
CERTIFICATE = Path(os.environ.get("WALLET_TEST_CERTIFICATE") or FOLDER / "https/gdk.test.pem")
CLIENT = os.environ.get("WALLET_TEST_APPLICATION", "")
DONE, REFUSED, TRY_LATER = 0, 1, 3

CHECK_GITLAB = """
raise 'not a development GitLab' unless Rails.env.development?
raise "this GitLab is #{Gitlab.config.gitlab.url}" unless Gitlab.config.gitlab.url == ENV.fetch('TRIAL_GITLAB')
"""
CREATE_USER = """
name = ENV.fetch('TRIAL_USER')
organization = Organizations::Organization.default_organization
User.create!(username: name, name: 'Wallet test', email: "#{name}@example.com", password: ENV.fetch('TRIAL_PASSWORD'),
  organization: organization, confirmed_at: 3.days.ago, created_at: 3.days.ago) do |user|
  user.assign_personal_namespace(organization)
end
puts 'created'
"""
DELETE_USER = """
user = User.find_by_username!(ENV.fetch('TRIAL_USER'))
raise 'not a test user' unless user.username.start_with?('wallet-test-') && user.email.end_with?('@example.com')
Users::DestroyService.new(User.admins.first).execute(user, hard_delete: true, skip_authorization: true)
puts Users::GhostUserMigration.exists?(user: user) || !User.exists?(user.id) ? 'deleting' : 'still there'
"""


@dataclass
class Form:
    action: str
    fields: dict[str, str] = field(default_factory=dict)


class Page(HTMLParser):
    """A page's forms, the wallet's status, and the link back to a wallet that GitLab refuses, if it has them."""

    def __init__(self, address: str, text: str) -> None:
        super().__init__()
        self.address, self.text = address, text
        self.forms: list[Form] = []
        self.wallet_status: str | None = None
        self.way_back: str | None = None
        self._form: Form | None = None
        self.feed(text)

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = {name: value or "" for name, value in attrs}
        if values.get("data-testid") == "oc-wallet":
            self.wallet_status = values.get("data-status")
        if values.get("data-testid") == "oc-return-link":
            self.way_back = values["href"]
        if tag == "form":
            self._form = Form(urljoin(self.address, values.get("action", "")))
            self.forms.append(self._form)
        elif tag == "input" and self._form and values.get("name"):
            self._form.fields[values["name"]] = values.get("value", "")

    def handle_endtag(self, tag: str) -> None:
        if tag == "form":
            self._form = None

    def form(self, action: str, method: str = "post") -> Form:
        """The only form with this address and method."""
        found = [
            form
            for form in self.forms
            if form.action.split("?")[0] == GITLAB + action and form.fields.get("_method", "post") == method
        ]
        if len(found) != 1:
            title = re.search(r"<title>(.*?)</title>", self.text, re.DOTALL)
            raise AssertionError(f"{len(found)} forms for {action} at {self.address}: {title and title[1].strip()}")
        return found[0]


class Browser:
    """One signed-in user's session at GitLab."""

    def __init__(self) -> None:
        context = ssl.create_default_context(cafile=str(CERTIFICATE))
        cookies = HTTPCookieProcessor(http.cookiejar.CookieJar())
        self._opener = build_opener(HTTPSHandler(context=context), cookies)

    def open(self, address: str, fields: dict[str, str] | None = None) -> Page:
        data = urlencode(fields).encode() if fields is not None else None
        with self._opener.open(address, data, timeout=120) as answer:
            return Page(answer.url, answer.read().decode())

    def submit(self, form: Form, **fields: str) -> Page:
        return self.open(form.action, form.fields | fields)

    def sign_in(self, user: str, password: str) -> None:
        # From here GitLab returns to the wallet page. Its usual first page refuses users without projects.
        form = self.open(WALLET_PAGE).form("/users/sign_in")
        page = self.submit(form, **{"user[login]": user, "user[password]": password})
        if "/users/sign_in" in page.address:
            raise AssertionError("GitLab refused the sign-in")

    def agree(self, link: str) -> None:
        """Connect the wallet that showed this link, or go back to it if GitLab refuses."""
        page = self.open(link)
        self.open(page.way_back) if page.way_back else self.submit(page.form("/oauth/authorize"))

    def wallet_status(self) -> str | None:
        return self.open(WALLET_PAGE).wallet_status

    def report_lost(self, password: str) -> None:
        form = self.open(f"{WALLET_PAGE}/lost").form("/-/user_settings/wallet/lost")
        self.submit(form, current_password=password)


class Wallet:
    """The real program, with a folder of its own."""

    def __init__(self, folder: Path) -> None:
        self.environment = os.environ | {"WALLET": str(folder)}
        self._answer(["new"], self._new)
        self._answer(["setup", CLIENT], self._trust)

    def _answer(self, arguments: list[str], talk) -> None:
        """Run a command that only takes answers from a terminal."""
        pid, terminal = pty.fork()
        if pid == 0:
            os.execve(FOLDER / "wallet.sh", ["wallet.sh", *arguments], self.environment)
        seen = ""

        def until(pattern: str) -> re.Match[str]:
            nonlocal seen
            while not (found := re.search(pattern, seen, re.DOTALL)):
                seen += os.read(terminal, 4096).decode(errors="replace").replace("\r", "")
            seen = seen[found.end() :]
            return found

        try:
            talk(until, lambda text: os.write(terminal, f"{text}\n".encode()))
            while os.read(terminal, 4096):
                pass
        except OSError:  # The program has closed its terminal.
            pass
        finally:
            os.close(terminal)
        status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
        if status:
            raise AssertionError(f"wallet.sh {arguments[0]} ended with {status}")

    @staticmethod
    def _new(until, say) -> None:
        words = dict(re.findall(r"(\d+)  ([a-z]+)", until(r".*Press Enter when")[0]))
        say("")
        for _ in range(3):
            say(words[until(r"Word (\d+)\?")[1]])

    @staticmethod
    def _trust(until, say) -> None:
        until(r"SHA-256 of the file: \w{64}.*Type yes to go on:")
        say("yes")

    def run(self, command: str) -> tuple[int, str]:
        done = subprocess.run(
            [FOLDER / "wallet.sh", command],
            env=self.environment,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=180,
        )
        return done.returncode, done.stdout

    def connect(self, browser: Browser) -> tuple[int, str]:
        """Connect, and agree at GitLab as the browser's user."""
        with subprocess.Popen(
            [FOLDER / "wallet.sh", "connect"],
            env=self.environment,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        ) as program:
            assert program.stdout
            said = ""
            try:
                for line in program.stdout:
                    said += line
                    if link := re.search(rf"{re.escape(GITLAB)}/oauth/authorize\S+", line):
                        browser.agree(link[0])
                        break
                said += program.stdout.read()
                return program.wait(180), said
            finally:
                program.kill()

    def credentials(self) -> set[tuple[str, str]]:
        """Which credentials it has, and until when."""
        _, said = self.run("show")
        return set(re.findall(r"^- (Account|Anonymous visits).*?until (\d{4}-\d\d-\d\d)", said, re.MULTILINE))


def rails(script: str, wanted: str, **environment: str) -> None:
    """Run a script in the GDK's GitLab."""
    done = subprocess.run(
        ["mise", "exec", "--", "bundle", "exec", "rails", "runner", "-"],
        cwd=REPOSITORY,
        env=os.environ | {"RAILS_ENV": "development", "TRIAL_GITLAB": GITLAB} | environment,
        input=CHECK_GITLAB + script,
        capture_output=True,
        text=True,
        timeout=300,
    )
    if done.stdout.split()[-1:] != wanted.split()[-1:]:
        raise AssertionError(f"rails runner: {done.returncode} {done.stdout[-300:]} {done.stderr[-1500:]}")


def check_settings() -> None:
    """Refuse any GitLab that isn't local, and skip the test if something it needs is missing."""
    address = urlsplit(GITLAB)
    if address.scheme != "https" or address.hostname not in LOCAL_HOSTS:
        raise AssertionError(f"{GITLAB} isn't a local development GitLab with https")
    for name in ("WALLET_TEST_FOLDER", "WALLET_TEST_APPLICATION"):
        if not os.environ.get(name):
            raise unittest.SkipTest(f"{name} isn't set: see oc/spec/README.md")
    for file in (FOLDER / "wallet.sh", FOLDER / "psn-wallet", FOLDER / "unfurl-credential-helper.mjs", CERTIFICATE):
        if not file.is_file():
            raise unittest.SkipTest(f"{file} is missing")


def signing_service() -> int:
    """The process ID of the signing service in the wallet's folder."""
    found = subprocess.run(["lsof", "-t", "-nP", "-iTCP:8791", "-sTCP:LISTEN"], capture_output=True, text=True)
    if not found.stdout.strip():
        raise unittest.SkipTest(f"the signing service isn't running: start.sh in {FOLDER}")
    pid = int(found.stdout.split()[0])
    command = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True).stdout
    place = subprocess.run(["lsof", "-a", "-p", str(pid), "-d", "cwd", "-Fn"], capture_output=True, text=True).stdout
    if "src/main.ts" not in command or f"n{FOLDER}\n" not in place:
        raise AssertionError("another program uses port 8791")
    return pid


@contextmanager
def paused(pid: int) -> Iterator[None]:
    os.kill(pid, signal.SIGSTOP)
    try:
        yield
    finally:
        os.kill(pid, signal.SIGCONT)


class WalletWithGitlab(unittest.TestCase):
    """The steps build on each other, so it's one test."""

    def setUp(self) -> None:
        # macOS starts threads for the network. The children of pty.fork() start another program at once.
        warnings.filterwarnings("ignore", "This process .* is multi-threaded", DeprecationWarning)
        check_settings()
        self.service = signing_service()
        folder = tempfile.TemporaryDirectory(prefix="wallet-test-")
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.user, self.password = f"wallet-test-{secrets.token_hex(5)}", secrets.token_urlsafe(24)
        account = {"TRIAL_USER": self.user, "TRIAL_PASSWORD": self.password}
        rails(CREATE_USER, "created", **account)
        self.addCleanup(rails, DELETE_USER, "deleting", **account)
        self.browser = Browser()
        self.browser.sign_in(self.user, self.password)

    @contextmanager
    def step(self, name: str) -> Iterator[None]:
        start = time.monotonic()
        yield
        print(f"ok  {name} ({time.monotonic() - start:.0f} s)", flush=True)

    def test_wallet(self) -> None:
        with self.step("a new account has no wallet"):
            self.assertEqual(self.browser.wallet_status(), "none")
        wallet = Wallet(self.folder / "first")

        with self.step("while the signing service doesn't answer, the wallet asks to try later"):
            with paused(self.service):
                status, said = wallet.connect(self.browser)
            self.assertEqual(status, TRY_LATER, said)
            self.assertEqual(wallet.credentials(), set())
            self.assertEqual(self.browser.wallet_status(), "unfinished")

        with self.step("afterwards it connects and gets both credentials"):
            status, said = wallet.connect(self.browser)
            self.assertEqual(status, DONE, said)
            self.assertIn("Connected.", said)
            credentials = wallet.credentials()
            self.assertEqual({kind for kind, _ in credentials}, {"Account", "Anonymous visits"})
            self.assertEqual(self.browser.wallet_status(), "connected")

        with self.step("the same wallet can connect again"):
            status, said = wallet.connect(self.browser)
            self.assertEqual(status, DONE, said)
            self.assertEqual(wallet.credentials(), credentials)

        with self.step("another wallet is refused"):
            other = Wallet(self.folder / "other")
            status, said = other.connect(self.browser)
            self.assertEqual(status, REFUSED, said)
            self.assertIn("your account is connected to another wallet", said)
            self.assertEqual(other.credentials(), set())
            self.assertEqual(self.browser.wallet_status(), "connected")

        with self.step("the first wallet still works"):
            status, said = wallet.run("update")
            self.assertEqual(status, DONE, said)

        with self.step("a wallet that was reported lost can't connect any more"):
            self.browser.report_lost(self.password)
            self.assertIn(self.browser.wallet_status(), {"ending", "waiting"})
            status, said = wallet.connect(self.browser)
            self.assertEqual(status, REFUSED, said)
            self.assertNotIn("Connected.", said)
            print(said.splitlines()[-1])


if __name__ == "__main__":
    unittest.main(verbosity=1)
