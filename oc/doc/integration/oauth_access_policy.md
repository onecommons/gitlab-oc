---
title: Control who can sign in to your application
---

An application that uses "Sign in with Unfurl Cloud" can leave access control to
Unfurl Cloud: you set rules on the OAuth application, and only users who meet
them can sign in. The application needs nothing more than a standard OAuth 2.0 or
OpenID Connect library.

## Set the rules

1. Create or edit the OAuth application, in the settings of a group or in your
   user settings.
1. Under **Who can sign in**, fill in the rules. A user must meet all of them:
   - **Members of project** and **Minimum project role**. With **Anyone who can
     see the project**, being able to see the project is enough, and the other
     rules are not checked.
   - **Members of group** and **Minimum group role**, for group applications.
   - **Account type**, to leave out external users. It needs a project or group rule.
1. Optional. Set **Access token lifetime**.

An application can only refer to projects and groups that belong to its owner:

| The application belongs to | Its rules can name |
|----------------------------|--------------------|
| A group | Projects and groups in that group |
| A user | Projects in their personal namespace |
| The instance | Anything |

If a project or group is moved out of the owner's namespace, nobody can sign in
until the rules are changed. Administrators have to meet the rules like everyone
else.

## Handle a denied sign-in

A user who does not meet the rules is sent back to your redirect URI with the
standard error, and your application decides what to show:

```plaintext
https://app.example.com/callback?error=access_denied&error_description=...&state=...
```

## Remove access

Users can lose access after they sign in. How soon your application notices
depends on what it does:

| Your application | Access ends |
|------------------|-------------|
| Refreshes its access tokens | When the access token expires. The refresh fails with `invalid_grant`, and the user's other tokens for the application are revoked. |
| Calls [`POST /oauth/introspect`](https://datatracker.ietf.org/doc/html/rfc7662) with its client credentials and the user's token | At the next call, which answers `{"active": false}`. |
| Only uses OAuth to sign users in | At the next sign-in |
