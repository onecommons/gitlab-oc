---
title: Anonymous credentials
---

With anonymous credentials, the [wallets](../user/profile/wallet.md) of your users can show
providers that they have an account on your instance, without saying which one.

A separate signing service signs the credentials. GitLab checks the user's account, and
sends the service a random number instead of the user's name, email address, or ID.

## Turn on anonymous credentials

Prerequisites:

- You must be an administrator.
- The signing service must run where your GitLab servers can reach it, but the internet can't.

1. Put the secret that GitLab shares with the signing service in a file on every server that
   runs Puma or Sidekiq. By default, GitLab reads `.gitlab_credential_issuer_secret` in its
   root directory. To use another file, set the `UNFURL_CREDENTIAL_ISSUER_SECRET_FILE`
   environment variable to its path.
1. In the **Admin** area, create an instance OAuth application for the wallets:
   - Clear **Trusted** and **Confidential**.
   - Don't turn on the device authorization grant.
   - Select only the `cloud.unfurl.credential` scope.
1. In the **Admin** area, select **Settings** > **General**, and expand
   **Anonymous credentials**.
1. Enter the application's ID and the URL of the signing service.
1. Select **Let users connect a wallet and get anonymous credentials**, and then
   **Save changes**.

If you turn anonymous credentials off, wallets can't connect or renew. Credentials they
already have work until they expire.

Changing the application disconnects no wallet, but every wallet has to sign in again.

## When a wallet is disconnected

When a user reports a lost wallet, or their account is deleted, a background job tells the
signing service. It runs every five minutes and repeats until the service answers, even if
anonymous credentials are turned off. Don't remove the service's URL before that.

You can't delete an organization while wallets of its deleted users are still being
disconnected. If the signing service is gone for good, give up on them:

```shell
bundle exec rake "gitlab:oc:give_up_credential_enrollments[<organization_id>]"
```

> [!warning]
> The signing service then never learns that these wallets ended, and keeps what it stores
> about them.

## Go back to a version without anonymous credentials

An earlier version refuses to save any setting while it finds the settings of this feature.
Before you go back:

1. Turn anonymous credentials off.
1. Wait at least five minutes, so that the background job runs once more. Keep the signing
   service running until the job has ended all lost wallets. In a
   [Rails console](operations/rails_console.md), this must return `0`:

   ```ruby
   OC::Authn::CredentialEnrollment.ending.count
   ```

1. In the **Admin** area, delete the OAuth application for the wallets. An earlier version
   would treat it like any other application.
1. In the Rails console, remove the settings. This also removes the minimum account age for
   [private user IDs](../integration/oauth_pairwise_ids.md), which earlier versions might
   not know either:

   ```ruby
   settings = ApplicationSetting.current_without_cache
   others = settings.oauth_settings.reject { |name, _| name.start_with?('oc_') }
   settings.update_columns(oauth_settings: others)
   ApplicationSetting.expire
   ```

Don't save any settings between these commands and the change of version.
