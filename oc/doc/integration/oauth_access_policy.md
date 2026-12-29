---
title: Control who can sign in to your application
parent:
  text: OAuth applications
  path: integration/oauth_provider.md
---

An application that uses "Sign in with Unfurl Cloud" can leave access control to
Unfurl Cloud. You set rules on the OAuth application, and only users who meet
them can sign in. You can use any standard OAuth 2.0 or OpenID Connect library.

For how to create and manage applications, see
[OAuth applications](oauth_provider.md). For the requests your application
sends, see the [OAuth 2.0 API](../api/oauth2.md).

## Set the rules

You need an OAuth application that belongs to
[you](oauth_provider.md#create-a-user-owned-application),
[a group](oauth_provider.md#create-a-group-owned-application), or
[the instance](oauth_provider.md#create-an-instance-wide-application).
To set the rules:

1. Create or edit the application.
1. Under **Who can sign in**, fill in the rules you need. The role fields start
   at **Developer**.
   - **Members of project**: a project path or ID.
   - **Minimum project role**: a role, or **Anyone who can see the project**.
   - **Members of group**: a group path or ID. Applications that belong to a
     user don't have this field.
   - **Minimum group role**: a role.
   - **Minimum account type**: **Any**, **External**, **Regular**, or
     **Administrator**.
   - **Access token lifetime (seconds)**: from 300 to 7200. The lifetime set for
     the instance is the maximum.
1. Select **Save application**.

If you leave the project, group, and account fields empty, everyone can sign in.

## Who meets the rules

A user must meet every rule you set. A blocked or deactivated user meets none.

- **Roles** count whether the user is a direct member, inherits the membership
  from a parent group, or has it through an invited group. Pending invitations
  and access requests don't count.
- **Anyone who can see the project** admits every user to a public
  project. An internal project also admits every user who isn't external, and
  its members. A private project admits only its members. Users must still meet
  your other rules.
- **Minimum account type** is a minimum. **External** admits every account,
  including regular users and administrators. **Regular** excludes external
  users. **Administrator** admits only administrators.
- **Administrators** need membership like everyone else.

The rules apply to users. Tokens from the client credentials flow have no user,
so Unfurl Cloud doesn't check them.

## What rules can name

| The application belongs to | Its rules can name |
|----------------------------|--------------------|
| A group | Projects and groups in that group |
| A user | Projects in their personal namespace |
| The instance | Any project or group |

An application that belongs to a user or a group must name a project or group if
it sets a minimum account type. An instance application can set the account type
alone.

You can rename a named project or group, and the rule still applies to it. If
you delete it, schedule it for deletion, or move it out of the owner's
namespace, nobody can sign in until you restore it or change the rules.

## Add a sign-in button

Use an OpenID Connect library or a login proxy where you can. On the
application, select the `openid` scope. Also select `profile` or `email` if your
library requests them. Without `email`, your application receives only the user's
public email address, which can be empty. Then give the library:

- The issuer: `https://unfurl.cloud`.
- The client ID and secret of your application.
- The redirect URI that you entered on the application.

The library handles the rest of the sign-in. For the claims it receives, see
[OpenID Connect](openid_connect_provider.md#shared-information).

For the button, link to the route in your application that starts the sign-in:

```html
<a href="/auth/unfurl-cloud"
   style="display:inline-flex;align-items:center;gap:8px;padding:8px 16px;border:1px solid #bfbfc3;border-radius:8px;color:#28272d;background:#fff;text-decoration:none;font:600 14px sans-serif">
  <img src="/images/unfurl-cloud-icon.svg" alt="" width="20" height="20">
  Sign in with Unfurl Cloud
</a>
```

Download a copy of the
[icon](https://unfurl.cloud/-/oc/assets/unfurl-cloud-icon.svg), and serve it
from your application.

Without a library, make that route create a random `state` for each sign-in and
redirect to `/oauth/authorize` on Unfurl Cloud. Check the `state` when the user
returns. A static link to Unfurl Cloud can't carry a new `state`, so an attacker
could sign your user in to the attacker's account. For the requests, see the
[authorization code flow](../api/oauth2.md#authorization-code-flow).

## Handle a denied sign-in

Unfurl Cloud checks the rules at every sign-in, even for trusted applications
and users who authorized yours before.

In the authorization code flow, a denied user who hasn't authorized your
application gets the message `You do not have access to this application.` on Unfurl Cloud,
with a link back to your application. Your application hears about the denial
only if they select the link. This way, a site can't find out who its visitors
are before they agree to sign in.

The link goes to your redirect URI with the standard error. Unfurl Cloud sends
denied users there directly if they authorized your application before, or if it
is trusted:

```plaintext
https://app.example.com/callback?error=access_denied&error_description=...&state=...
```

In the device authorization flow, the user sees
`You do not have access to this application.` on Unfurl Cloud. Your device
receives `access_denied` when it next polls.

## Remove access

A user can stop meeting the rules after they sign in. You can also change the
rules. Saving new rules revokes no tokens. When your application notices depends
on what it does:

| Your application | Access ends |
|------------------|-------------|
| Refreshes its access tokens | At the next refresh, which fails with `invalid_grant`. |
| Calls [`POST /oauth/introspect`](https://datatracker.ietf.org/doc/html/rfc7662) with its client credentials and the user's token | At the next call, which answers `{"active": false}`. |
| Only signs users in | At the next sign-in. A sign-in that is under way fails with `invalid_grant` when you exchange the code. |

When the rules deny a refresh or an introspection, Unfurl Cloud also revokes the
user's other tokens for your application. Until then, an access token keeps
working until it expires. Set a shorter **Access token lifetime (seconds)** to
limit that time. A new lifetime applies to tokens issued after you save it.

## End sessions when a user is blocked or changes their password

When a user gets a new password, Unfurl Cloud revokes their tokens for applications that
only sign users in. Such tokens have no scopes other than `openid`, `profile`, `email`,
and `read_user`. Unfurl Cloud also refuses to refresh any token of a user who is blocked,
banned, or deactivated. It doesn't notify your application. To find out:

1. Refresh the token regularly, for example once an hour.
1. If the answer is `invalid_grant`, end the user's session in your application.

Each refresh token works only once. Refresh one session at a time, and save the new token
before you use it. If an answer gets lost, the next refresh also fails with
`invalid_grant`, and the user has to sign in again. Don't end sessions for other answers,
such as `429` or `503`. Try again later instead.

Tokens with other scopes, such as `api`, keep working.

## Give users different access in your application

The sign-in rules only answer whether a user can sign in. They have no separate
levels for reading and writing. Set them to the lowest role that should get in.

To let only some of those users write, ask Unfurl Cloud from your application.
Select the `read_user` scope on the application, and request it at sign-in. Then
send the user's access token, the project or group, and the role that writing
needs:

```shell
curl --header "Authorization: Bearer <user_access_token>" \
  --url "https://unfurl.cloud/api/v4/oc/access_check?method=POST&auth_project=<project_id>&auth_project_access=developer"
```

A user with at least that role gets `"allowed": true` and their details. Anyone
else gets:

```json
{"allowed":false}
```

Treat every status other than `200` as denied. If you get `401`, refresh the
token and ask again. For all parameters, see
[check access rules from an API gateway](gateway_access_check.md#parameters).

Ask at sign-in and after each token refresh, or before a sensitive write. An
answer you keep for longer can be out of date.

Instance administrators need membership in this check too.

OAuth scopes don't do this job. They limit what your application can do in
Unfurl Cloud, not what a user can do in your application.

### Group roles in OpenID Connect claims

For groups, an application that uses OpenID Connect can read
[claims](openid_connect_provider.md#shared-information) instead. Each claim lists
full group paths.

| Claim | Lists | Returned in |
|-------|-------|-------------|
| `groups_direct` | Groups the user is a direct member of. | ID token |
| `groups` | Those groups and all their subgroups. | `/oauth/userinfo` |
| `https://gitlab.org/claims/groups/owner` | Groups where the user is a direct member with the Owner role. | `/oauth/userinfo` |
| `https://gitlab.org/claims/groups/maintainer` | The same, for the Maintainer role. | `/oauth/userinfo` |
| `https://gitlab.org/claims/groups/developer` | The same, for the Developer role. | `/oauth/userinfo` |

The role claims differ from the sign-in rules. They leave out roles inherited
from a parent group or received through an invited group. A group the user owns
isn't in the `developer` claim. If the user has no group for a role claim, the
claim is missing. No claim lists project roles.
