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
it is the only one that it lets in.

Unfurl Cloud encrypts the variables and the token, and stores only a digest of the
credential. This API doesn't return the variables to users, but whoever can create
an enrollment token can use it to fetch them.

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
{"name":"production.my-blog","version":"0b8f9c1e-6a55-4a0e-9f0b-2f6d1c7e4a83","updated_at":"2026-12-28T08:00:00.000Z","enrolled_at":null}
```

The content is any text of up to 256 KiB. `version` is a random value that changes
each time you publish. `enrolled_at` is when the last machine enrolled, or `null`.
A project can have up to 1,000 machine environments.

To see this again without publishing, send a `GET` request to the same URL.

## Create an enrollment token

```shell
curl --request POST --header "PRIVATE-TOKEN: <your_access_token>" \
  --url "https://unfurl.cloud/api/v4/projects/<project_id>/oc/machine_environments/production.my-blog/enrollment_token"
```

```json
{"token":"<enrollment_token>","expires_at":"2026-12-28T09:00:00.000Z"}
```

Until a machine uses the token, the same request returns the same token, valid for
another hour. A machine that is still starting can then use the token from an earlier
deployment. After that you get a new token, for a machine that replaces the first
one. The first machine keeps its access until the new one enrolls.

If the token in your user data changes with each deployment, some cloud providers
replace the machine. Configure the deployment to ignore that change.

## Fetch the variables on the machine

Make a credential of 43 to 128 letters, digits, `-`, or `_`, keep it in a file
that only root can read, and register it. Each machine environment needs its own
credential.

```shell
curl --fail --request POST --header "Content-Type: application/json" \
  --header "X-Unfurl-Enrollment-Token: <enrollment_token>" \
  --header "X-Unfurl-Machine-Credential: <credential>" \
  --url "https://unfurl.cloud/api/v4/oc/machine_environment"
```

The token works only once. If the machine doesn't get the answer, it might have
enrolled anyway, so try to fetch the content before you give up:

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

Deleting the project ends the access, too, even while the deletion is only
scheduled. Archiving the project doesn't. The machine keeps what it already fetched.

A machine keeps its access when the person who deployed it leaves the project. If
that person could have kept the machine's credential, delete the variables and
replace the machine.

## A machine can't enroll

If a machine can't enroll with a token that hasn't expired, something else might
have used the token, and can now fetch the variables:

1. Delete the machine environment. Do this first, or the new passwords go to
   whoever used the token.
1. Change the passwords.
1. Publish the variables, create an enrollment token, and replace the machine.
