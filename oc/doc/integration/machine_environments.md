---
title: Deliver environment variables to a deployed machine
---

A deployed machine can fetch the environment variables of its application from
Unfurl Cloud. The variables, such as passwords, then don't have to be in the
machine's user data, which anyone who can view the machine at the cloud provider
can read.

1. The deployment publishes the variables, and creates an enrollment token.
1. The deployment puts only the enrollment token in the user data.
1. When the machine first starts, it makes a credential of its own, and uses the
   enrollment token to register it.
1. The machine fetches the variables with that credential, then and later.

The enrollment token works for one machine, for an hour. The first machine to use
it is the only one that it lets in. If a machine can't enroll with a new token,
something else might have used the token. In that case, change the passwords and
create a new token.

Unfurl Cloud encrypts the variables, and stores only digests of the token and
the credential. Users can replace the variables, but this API never returns them
to a user.

## Publish the variables

Prerequisites:

- The Maintainer or Owner role for the project.
- A personal, project, or group access token with the `api` scope.

Choose a name for each application on each machine. It can contain letters,
digits, `_`, `.`, and `-`.

```shell
curl --request PUT --header "PRIVATE-TOKEN: <your_access_token>" \
  --form "content=<app.env" \
  --url "https://unfurl.cloud/api/v4/projects/<project_id>/oc/machine_environments/production.my-blog"
```

```json
{"name":"production.my-blog","version":"5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03","updated_at":"2026-12-28T08:00:00.000Z","enrolled_at":null}
```

The content is any text of up to 256 KiB. `version` is its SHA-256 digest. Treat
it as sensitive if the content would be easy to guess. `enrolled_at` is `null`
until a machine uses the latest enrollment token.

To see this again without publishing, send a `GET` request to the same URL.

## Create an enrollment token

```shell
curl --request POST --header "PRIVATE-TOKEN: <your_access_token>" \
  --url "https://unfurl.cloud/api/v4/projects/<project_id>/oc/machine_environments/production.my-blog/enrollment_token"
```

```json
{"token":"<enrollment_token>","expires_at":"2026-12-28T09:00:00.000Z"}
```

You can't read the token again. A new token replaces one that hasn't been used. A
machine that already enrolled keeps its access until another machine enrolls.

Create a token only when you create or replace a machine. A new token on each
deployment changes the user data, which makes some cloud providers replace the
machine.

## Fetch the variables on the machine

Make a credential of 43 to 128 letters, digits, `-`, or `_`, keep it in a file
that only root can read, and register it:

```shell
curl --fail --request POST --header "X-Unfurl-Enrollment-Token: <enrollment_token>" \
  --header "X-Unfurl-Machine-Credential: <credential>" \
  --url "https://unfurl.cloud/api/v4/oc/machine_environment"
```

If the machine doesn't get the answer, it can repeat the request with the same
credential until the token expires.

Then fetch the content:

```shell
curl --fail --header "X-Unfurl-Machine-Credential: <credential>" \
  --url "https://unfurl.cloud/api/v4/oc/machine_environment"
```

To fetch it only when it changed, send the `ETag` of the last response as
`If-None-Match`. The response is then `304 Not Modified`.

A machine can send 30 requests each minute.

## Remove a machine's access

To delete the variables and the machine's access:

```shell
curl --request DELETE --header "PRIVATE-TOKEN: <your_access_token>" \
  --url "https://unfurl.cloud/api/v4/projects/<project_id>/oc/machine_environments/production.my-blog"
```

Deleting the project does the same. The machine keeps what it already fetched.
