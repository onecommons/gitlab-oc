---
title: Private user IDs for OAuth applications
parent:
  text: OAuth applications
  path: integration/oauth_provider.md
---

An OAuth application can recognize returning users without learning who they
are. When a user signs in to an application with private user IDs, the
application gets an ID that:

- Stays the same each time that user signs in.
- Is different in every other application, unless you choose to share it.
- Doesn't say which Unfurl Cloud account it belongs to.

The application doesn't get the user's name, username, email address, avatar,
or groups. Use private user IDs when you need to count or remember users, for
example for a free tier, but don't need to know who they are.

Sign-in is not anonymous. Unfurl Cloud can see who signs in to which application,
and when. Your application still sees the user's network address, and anything
the user tells it. See [what can still identify a user](#what-can-still-identify-a-user).

## Turn on private user IDs

New installations and upgrades have private user IDs turned off. Turn them on after
every server runs a version that has them. An earlier version answers these
applications with the user's real ID and profile.

In a [Rails console](../administration/operations/rails_console.md), run:

```ruby
Feature.enable(:oc_pairwise_oauth_applications)
```

Turning the flag off again only stops people from creating these applications.

Back up the encryption keys in the instance's secrets file together with the database.
Without the keys, every private ID is lost.

> [!warning]
> Never restore or edit the `oc_oauth_pairwise_applications` table on its own. An
> application without its row in that table gets its users' real IDs and profiles.

## Go back to a version without private user IDs

An earlier version gives applications with private user IDs their users' real IDs and
profiles, so delete these applications first:

1. In a Rails console, run `Feature.disable(:oc_pairwise_oauth_applications)`.
1. Wait two minutes, until every server knows that the flag is off.
1. Delete every application that uses private user IDs. The database migration refuses
   to roll back while any are left.
1. Install the earlier version.

## Create an application with private user IDs

Choose private user IDs when you create the application. You can't turn them on
or off later, so to use them in place of an existing application, create a new one.

To create the application:

1. [Create an application](oauth_provider.md) for yourself, a group, or the
   instance.
1. In **Redirect URI**, enter HTTPS addresses that are all on one host. You can change
   the path later, but not the host.
   `http://localhost` is refused too, so to test on your own computer, serve your
   application over HTTPS with a local certificate.
1. Select **Confidential**.
1. In **Scopes**, select only `openid`.
1. Under **Private user IDs**, select **Give this application a private ID for
   each user, and nothing else about them**.
1. Optional. If you already have applications with private user IDs, use
   **Use the same user IDs as** to share the IDs of one of them.
1. Select **Save application**.

## Share IDs between applications

Applications with the same owner can share IDs, for example an API and its
dashboard. When users sign in, they see the names of the other applications that
get the same ID, and whether any that got it have been deleted.

You choose this when you create an application, and it can't be changed later.

## Move to a new domain

> [!warning]
> If you delete an application that doesn't share its IDs, the IDs are lost.
> A new application gives every user a different ID, and you can't recover the
> old ones.

An application can't change the host of its redirect URIs. To move to another
host and keep the IDs:

1. [Create an application](#create-an-application-with-private-user-ids) with
   the same owner and the new redirect URIs. In **Use the same user IDs as**,
   select the old application.
1. Change your service to use the new application's ID and secret.
1. Sign in through the new application, and check that you get the same ID as
   before.
1. Delete the old application.

Users are asked to authorize the new application the next time they sign in.

You can't move the IDs to an application with a different owner. If more than
one person runs your service, create the application in a group.

## Read the ID

Use any OpenID Connect library, and request only the `openid` scope. The ID is
the `sub` claim of the ID token, and of the response from `/oauth/userinfo`.
Treat it as text of up to 255 characters.

The application gets only these claims:

| Where | Claims |
|---|---|
| ID token | `iss`, `sub`, `aud`, `exp`, `iat`, `nonce` |
| `/oauth/userinfo` | `sub` |

Renewing the application's secret doesn't change the IDs. A user who deletes
their account and registers again gets a new ID, and one person can have several
accounts, so don't rely on the ID alone to enforce a limit for each person.

## Users approve each sign-in

Users see the consent page each time your application sends them to Unfurl Cloud
to sign in, even if they approved it before. Without the page, two applications
could pass a returning user from one to the other and match the two IDs unnoticed.

To ask less often, keep users signed in to your application for longer, or use the
refresh token. A request with `prompt=none` never succeeds: it fails with
`consent_required`, or with `login_required` if the user is signed out.

## What can still identify a user

Private user IDs keep Unfurl Cloud from telling your application who someone is.
They can't prevent every way to work it out:

- Unfurl Cloud shows signed-in users when an account was created and the last day it
  was active. Someone who creates an account to sign in to your application might be
  recognized by the time.
- Two applications that work together can match a user who signs in to both, one right
  after the other. If the user already approved the second one and it is an ordinary
  application, it can recognize them without showing a page.
- Network addresses, browser details, and anything the user tells an application
  can be compared with other sources.

Don't promise your users that they are anonymous.

## What doesn't work

An application with private user IDs can't:

- Use any scope except `openid`. The API and Git refuse its access tokens as if they
  were invalid.
- Have [rules for who can sign in](oauth_access_policy.md). Changing the members
  of a group and watching who can still sign in would reveal who has which ID.
  You can still set the access token lifetime.
- Use the device authorization grant.
- Send the `max_age` parameter. The request fails with `invalid_request`, because
  the answer would include the time the user signed in to Unfurl Cloud.
- Be used with [access checks by the API gateway](gateway_access_check.md), which
  need the user's real ID.
