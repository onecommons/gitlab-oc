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

You get an email for every new connection. The credentials expire at the end of a month,
and your wallet renews them by itself. Your account can have one wallet at a time.

## Move to another device

Restore the wallet there from its recovery words, and connect it. It's still the same
wallet to Unfurl Cloud and to your providers.

## Replace a lost wallet

If you still have the recovery words, restore the wallet instead. Replace it only if you
lost the wallet and its recovery words.

> [!warning]
> You can't undo this. Providers see you as a new person afterwards, and accounts and
> quotas you had with the old wallet don't move over.

1. In the upper-right corner, select your avatar.
1. Select **Edit profile**.
1. In the left sidebar, select **Access** > **Wallet**.
1. Select **Replace a lost wallet**.
1. Enter your password, and select **End connection**. If your account has no password,
   select **Send confirmation link** and open the link in the email while you're signed in.

The old wallet can't renew its credentials any more, but the ones it holds work until they
expire. You can connect a new wallet after that. The **Wallet** page shows the date, which
is an estimate until the old wallet is fully disconnected.

The number of replacements in 12 months is limited.
