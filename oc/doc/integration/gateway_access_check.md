---
title: Check access rules from an API gateway
---

An API gateway can ask Unfurl Cloud whether a user meets the access rules of an
API, instead of looking up projects and memberships itself.

```plaintext
GET /api/v4/oc/access_check
```

| Parameter | Description |
|-----------|-------------|
| `method` | Required. HTTP method of the request to the gateway. `GET` and `HEAD` need the read level of a rule, any other method the write level. |
| `auth_project`, `auth_group` | ID or full path. |
| `auth_project_access`, `auth_group_access` | `guest`, `reporter`, `developer`, `maintainer` or `owner` (default). For projects also `public`: being able to see the project is enough, and the other rules are not checked. |
| `auth_access` | `external`, `normal` or `admin`. |

Any rule can have a level for each kind of request, for example
`auth_project_access[read]=reporter&auth_project_access[write]=maintainer`.
Leave out rules you do not use: a blank or unknown `auth_*` parameter is an error.

## Whose access is checked

| Credential | `X-Unfurl-Check-User` header | The answer is for |
|------------|------------------------------|-------------------|
| The user's token (`read_user` is enough) or session cookie | Not allowed | That user |
| Gateway token | None | A guest |
| Gateway token | User ID | That user |
| None | Not allowed | A guest |

A gateway token is a project or group access token with the `oc_access_check`
scope, which allows nothing else. When it names a user, the rules must name a
project or group, and all of them must be in the token's own project or group and
readable by the token.

Use a gateway token for guests too. Requests without a credential share the rate
limit for the gateway's IP address.

## The answer

```json
{"allowed": true, "authtype": "private", "user": {"id": 123, "username": "ann", "name": "Ann", "public_email": "", "email": "ann@example.com"}}
```

- A denied user gets `{"allowed": false}`, also with status `200`. Treat every
  other status as denied.
- `authtype` is `public` only if a guest gets the same answer, so only `public`
  responses can be cached for everyone.
- `user` is left out for guests, and `email` when a gateway token names the user.

## Administrators

Instance administrators who use their own credential meet every project and
group rule, for writes too, if the project or group exists. This differs from
[signing in to an application](oauth_access_policy.md), where they have to meet
the rules like everyone else.

When a gateway token names the user, the answer never depends on whether they are
an administrator, because it would tell whoever holds the token. Administrators
then have to be members, and `auth_access=admin` is refused.
