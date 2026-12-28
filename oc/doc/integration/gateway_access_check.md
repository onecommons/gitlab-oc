---
title: Check access rules from an API gateway
---

An API gateway can ask Unfurl Cloud whether a user meets the access rules of an
API. The gateway sends the rules and the request's HTTP method, and Unfurl Cloud
answers allowed or denied. The gateway doesn't have to look up projects or
memberships itself.

An application can ask the same question with a user's own OAuth token. See
[give users different access in your application](oauth_access_policy.md#give-users-different-access-in-your-application).

## Create a gateway token

A gateway token lets your gateway check a guest, or a user it names. You don't
need one to check users by their own token or session cookie.

Prerequisites:

- The Owner role for the group, or the Maintainer or Owner role for the project.

To create the token:

1. Create a [group access token](../user/group/settings/group_access_tokens.md#create-a-group-access-token)
   or [project access token](../user/project/settings/project_access_tokens.md#create-a-project-access-token).
1. For the role, select **Guest**. It's enough, even for private projects.
1. For the scope, select only `oc_access_check`.

A group token covers its group, subgroups, and projects. A project token covers
only its project. The token stops working when it expires, so replace it before
then.

## Check a request

To check the user who sent a request to your gateway, forward their token:

```shell
curl --header "Authorization: Bearer <user_access_token>" \
  --url "https://unfurl.cloud/api/v4/oc/access_check?method=GET&auth_project=my-group/my-api&auth_project_access=developer"
```

```json
{"allowed":true,"authtype":"private","user":{"id":123,"username":"alex","name":"Alex Garcia","public_email":null,"email":"alex@example.com"}}
```

The `Authorization: Bearer` header takes an OAuth token or a personal access
token. If your gateway authenticates users by session cookie, forward the cookie
instead.

To check a user by ID, use your gateway token and name the user:

```shell
curl --header "PRIVATE-TOKEN: <your_access_token>" \
  --header "X-Unfurl-Check-User: 123" \
  --url "https://unfurl.cloud/api/v4/oc/access_check?method=GET&auth_group=my-group&auth_group_access=guest"
```

```json
{"allowed":true,"authtype":"private","user":{"id":123,"username":"alex"}}
```

A denied check also returns status `200`:

```json
{"allowed":false}
```

## Whose access is checked

| Credential | `X-Unfurl-Check-User` header | The answer is for |
|------------|------------------------------|-------------------|
| The user's token (`read_user` is enough) or session cookie | Not allowed | That user |
| Gateway token | None | A guest |
| Gateway token | User ID | That user |
| None | Not allowed | A guest |

Use your gateway token for guests too. Requests without a credential share the
rate limit for your gateway's IP address.

When you name a user, the rules must include `auth_project` or `auth_group`.
Every project and group you name must be covered by the token.

## Parameters

> [!warning]
> A request with no `auth_*` rules allows everyone, including guests. Make sure
> your gateway never drops the rules of a protected API. The exception is a
> request that names a user, which fails with `403`.

| Parameter | Description |
|-----------|-------------|
| `method` | Required. HTTP method of the request to your gateway, in uppercase. `GET` and `HEAD` are reads. Anything else is a write, including `get`. |
| `auth_project` | Project ID or full path. |
| `auth_project_access` | `public`, `guest`, `reporter`, `developer`, `maintainer`, or `owner` (default). |
| `auth_group` | Group ID or full path. |
| `auth_group_access` | `guest`, `reporter`, `developer`, `maintainer`, or `owner` (default). |
| `auth_access` | Minimum account type: `external` (any account), `normal` (not external), or `admin`. |

A user must meet every rule you send, and blocked or deactivated users meet
none. With `auth_project_access=public`, being able to see the project meets the
project rule. A guest meets it if the project is public, but meets no account or
group rule.

To let everyone in, including guests, name a public project with
`auth_project_access=public` and set no other rule.

A misspelled level, such as `develper`, is not an error: the answer is
`{"allowed":false}`.

### Different rules for reads and writes

Add `[read]` or `[write]` to any rule. With `curl`, also add `--globoff`:

```plaintext
auth_project_access[read]=reporter&auth_project_access[write]=maintainer
```

Set both sides. If you set only one, the other kind of request gets this:

| Rule with one side only | Result for the other kind of request |
|-------------------------|--------------------------------------|
| `auth_project_access`, `auth_group_access` | Requires `owner`. |
| `auth_access` | Denied. |
| `auth_project`, `auth_group` | Denied, or `403` if you name a user. |

## Response

| Field | Description |
|-------|-------------|
| `allowed` | `true` or `false`. |
| `authtype` | When allowed: `public` if a guest gets the same answer, otherwise `private`. |
| `user` | The checked user, when allowed. Left out for guests. |
| `user.name`, `user.public_email`, `user.email` | Left out when you name the user. |

Treat every status other than `200` as denied.

`authtype` is about the response from your API, not about this one. You can cache
that response for everyone only when `authtype` is `public`. Unfurl
Cloud sends the check itself with `Cache-Control: private, no-store`.

## Errors and limits

| Status | Cause |
|--------|-------|
| `400` | `method` is missing, an `auth_*` parameter is unknown or blank, or `X-Unfurl-Check-User` is not a user ID. |
| `401` | The token is invalid or expired. |
| `403` | The user's token lacks the `read_user`, `read_api`, or `api` scope, or the user is blocked. |
| `403` | The credential can't name a user, or the token doesn't cover the rules. |
| `403` | A request that names a user includes `auth_access=admin`. |
| `403` | A personal or OAuth token has the `oc_access_check` scope, or the token has fine-grained permissions. |
| `429` | Too many requests. |

A gateway token can make 6000 checks per minute. The `oc_access_check` scope
gives access to nothing else.

## Administrators

Instance administrators need the same membership as everyone else, as they do
when they [sign in to an application](oauth_access_policy.md). To admit only
administrators, use `auth_access=admin`.

An OAuth token meets `auth_access=admin` only if it has the `read_api` or `api`
scope. Otherwise, any application an administrator signs in to could use their
token on your API.

You can't use `auth_access=admin` when your gateway names a user, because a token
holder could find out who is an administrator.
