---
title: Wallet
---

A wallet holds anonymous credentials. A credential shows a provider that you have an
Unfurl Cloud account with a confirmed email address, without saying which account it is.

The **Wallet** page only appears if an administrator has
[set up anonymous credentials](../../administration/anonymous_credentials.md).

## Who can see what

- Providers don't get your name, username, or email address.
- At each provider, you choose whether it recognizes you when you return. Different
  providers can't tell that you're the same person.
- Unfurl Cloud can see that your account has a wallet, and when it renews the credentials.
  It never sees where you use them.

A provider still sees your network address, and anything you tell it yourself.

## Get a wallet

A wallet is an app that supports anonymous credentials from Unfurl Cloud. Ask the
administrators which wallets they accept.

## Connect a wallet

Prerequisites:

- Your email address must be confirmed.
- Your account must be old enough. If it's too new, the page says when you can connect.
- You must be signed in yourself. An administrator who impersonates you can't connect a wallet.

You start in the wallet, not on Unfurl Cloud:

1. In your wallet, choose Unfurl Cloud.
1. In the browser page that opens, check that you just started this yourself, and select
   **Connect wallet**.

You get an email when a wallet connects, and when it signs in again later. The credentials expire at the end of a month,
and your wallet renews them by itself. Your account can have one wallet at a time.

## Move to another device

Restore the wallet there from its recovery words, and connect it. It's still the same
wallet to Unfurl Cloud and to your providers.

## Disconnect a wallet

Disconnect your wallet if you want to stop using it. You can connect the same wallet again
at any time, and keep your accounts at providers.

1. In the upper-right corner, select your avatar.
1. Select **Edit profile**.
1. In the left sidebar, select **Access** > **Wallet**.
1. Select **Disconnect wallet**, and confirm.

The wallet can't renew its credentials any more, but the ones it holds work until they
expire. A new password for your account also disconnects the wallet. To use a different wallet, replace this one instead.

## Replace a lost wallet

If you still have the recovery words, restore the wallet instead. Replace it only if you
lost the wallet and its recovery words, or if you want to use a different wallet.

> [!warning]
> You can't undo this. Providers see you as a new person afterwards, and accounts and
> quotas you had with the old wallet don't move over.

1. In the upper-right corner, select your avatar.
1. Select **Edit profile**.
1. In the left sidebar, select **Access** > **Wallet**.
1. Select **Replace a lost wallet**.
1. Confirm that it's you:
   - Enter your password, and select **End connection**.
   - Or select **Send confirmation link**, open the link in the email while you're signed
     in, and select **End connection**.

The old wallet can't renew its credentials any more, but the ones it holds work until they
expire. You can connect a new wallet after that. The **Wallet** page shows the date, which
is an estimate until the old wallet is fully disconnected.

The number of replacements in 12 months is limited.

## If your wallet was stolen

Unfurl Cloud can't see or block money in a wallet. Someone who has only the wallet's file
still needs its password. Someone who has your recovery words needs nothing else.

If you still have the recovery words:

1. Restore the wallet on another device at once, and move the money to a new wallet with new
   recovery words.
1. Sign out the stolen device:
   - If you sign in with a password, change it. This also signs out your other browsers and
     disconnects the wallet.
   - If you sign in with another service, such as Google, secure your account there first.
     Then revoke the device under **Access** > **Active sessions**.
1. If the wallet is still connected, [disconnect it](#disconnect-a-wallet).
1. Connect the restored wallet again. You keep your accounts at providers.

The stolen copy can't renew its credentials any more. Until the ones it holds expire, the
thief can use them at providers as you.

If you don't have the recovery words, sign out the stolen device and
[replace the wallet](#replace-a-lost-wallet). You can't save the money.
