---
title: Getting Started with Unfurl Cloud on machines you already have
---

<!-- DRAFT, do not publish. Needs onecommons/std b02f442, unfurl f5388643 and unfurl-gui 069a417a or later, none released. Ghost was deployed to real machines with the unfurl CLI, not yet from Unfurl Cloud. Settle each CONFIRM comment first. -->

<div class="toc">

**On This Page**

 [[_TOC_]]
</div>

## Deploy your first application with Unfurl Cloud

Unfurl Cloud provides a catalog of **Application Blueprints**, which package together an application and the necessary configuration files to deploy it. You do not need a cloud provider account. Unfurl Cloud can also deploy to a server you already have, such as a rented virtual machine or your own hardware.

In this guide, you deploy [Ghost](https://ghost.org/) onto an existing machine over SSH.

**Prerequisites:**

- A machine that runs Ubuntu 24.04 or Debian 13, with at least 1000 MB of memory
- A public IPv4 address for the machine, with its SSH port open to Unfurl Cloud's deployment jobs
- Ports 80 and 443 open to the internet
- Ports 80, 443, and 2019 not used by another program on the machine
- A user on the machine that is `root`, or that can run `sudo` without a password
- An SMTP server that accepts mail on port 587

**Optional:** A DNS server of your own

## Before you use a machine that runs other things

Unfurl Cloud does not create, resize, or delete the machine. It does change it. A deployment:

- Installs Docker if it is missing, and the `jq`, `nvme-cli`, and `wget` packages.
- Installs the Docker Compose plugin, or replaces it if its version is older than 2.40.3.
- Adds files in `/var/app` and services in `/etc/systemd/system`.
- Starts a web server, Caddy, on ports 80 and 443.

Use a machine that has no other important work on it. You can deploy several applications from Unfurl Cloud to the same machine.

If you delete the deployment, Unfurl Cloud stops and removes Ghost, and removes the DNS record. Caddy keeps running, because other applications might use it. Your data stays in `/var/app/data`, in a directory with the deployment's name. If you deploy the same deployment again, it uses that data.

## Create an SSH key

Create a key that only Unfurl Cloud uses, so that you can remove its access later without changing your own.

1. On your computer, create a key without a passphrase:

   ```shell
   ssh-keygen -t ed25519 -N "" -C "unfurl-cloud" -f unfurl_cloud_key
   ```

1. Add the public key to the machine. Replace `<user>` and `<address>` with your own values:

   ```shell
   ssh-copy-id -i unfurl_cloud_key.pub <user>@<address>
   ```

1. Check that the key works and that the user can run `sudo` without a password:

   ```shell
   ssh -i unfurl_cloud_key -o IdentitiesOnly=yes <user>@<address> sudo -n true
   ```

   If the command prints nothing, the key and `sudo` both work.

1. Print the machine's host key, and copy the output:

   ```shell
   ssh <user>@<address> cat /etc/ssh/ssh_host_ed25519_key.pub
   ```

Anyone who has the private key can control the machine.

## Create an environment

An **Environment** holds the settings and credentials for your deployments.

1. Select **Dashboard** in the top bar, then select **Environments** in the left sidebar.
1. Select **Create New Environment**.
1. In **Environment Name**, enter a name. The name cannot begin with a number.
1. From the **Cloud Provider** list, select **Self-Hosted**, then select **Next**.

![The Create New Environment dialog, with the Cloud Provider list open](../img/getting_started/create_environment.png)

## Add your machine

On the environment's page:

1. Select **Add External Resource**.
1. Select the **Compute** tab, then select **Existing Machine (SSH)**.
1. In **Name**, enter a name for the machine, then select **Next**.

   ![The Add an external resource dialog, with Existing Machine (SSH) selected on the Compute tab](../img/getting_started/add_machine.png)

1. Fill in these fields:

   | Field | Value |
   |-------|-------|
   | **Address** | The machine's public IPv4 address |
   | **SSH port** | The machine's SSH port. The default is `22` |
   | **SSH user** | The user that you added the key for. The default is `root` |
   | **SSH private key** | The contents of `unfurl_cloud_key`, including the `BEGIN` and `END` lines |
   | **SSH host key** | The host key you copied |

   ![The form for an existing machine, with example values and an empty private key](../img/getting_started/machine_credentials.png)

   For the address, do not use a host name. Unfurl Cloud also uses this address for Ghost's DNS record.

   If you leave **SSH host key** empty, Unfurl Cloud accepts whichever key the server presents, so it cannot tell if another server answers in its place.

1. Select **Save Changes**.

To add more machines, repeat these steps. If they all accept the same key, you can enter it once instead.

### Use one key for several machines

An environment can hold one SSH login that its machines share.

1. On the environment's page, select **Add SSH connection**.
1. In **SSH user**, enter the user that you added the key for.
1. In **SSH private key**, paste the contents of `unfurl_cloud_key`.

   ![The SSH Connection form, with an example user and an empty private key](../img/getting_started/ssh_connection.png)

1. Select **Save Changes**.
1. When you add each machine, leave its **SSH private key** empty.

A machine without its own key uses the shared user and key, and ignores its own **SSH user**. A machine with its own key does not use the shared login.

<!-- CONFIRM: on Unfurl Cloud, a deployment fails if neither the machine nor the environment has a key. Both fields are optional in the forms. -->

## Add your mail server and DNS

Select **Add External Resource** again for each of these:

- On the **Mail** tab, add the mail server Ghost uses to send email. For most servers, select **Generic SMTP Server**, then enter its **SMTP host**, **User Name**, and **Secret** (the password).
- On the **DNS** tab, add your DNS server, if you have your own.

Select **Save Changes** after each one.

## Deploy Ghost

1. Select **Blueprints** in the top bar.
1. Scroll through the Application Blueprints and select **Ghost**.
1. In the **Available Deployment Blueprints** section, find **Existing machines (SSH)** and select **Deploy**.

   ![The Available Deployment Blueprints list for Ghost, with a Deploy button for each provider](../img/getting_started/deployment_blueprints.png)

1. Name your deployment.
1. From the **Select** dropdown list, select your environment, then select **Next**.

## Configure resources

1. Provide values for the **inputs**:

   - **Email Address**: the address Ghost sends email from.
   - **Subdomain**: the first part of your blog's address. The default is `ghost`.

1. Under **Components**, select **Connect** next to each resource and choose what you added to your environment:

   - **Compute**: your machine.
   - **Mail Server**: your mail server.
   - **DNS**: your DNS server, or **Unfurl Cloud DNS** if you do not have your own.

When you have provided the required inputs for a resource, you see a green check mark next to the resource's name. After every required resource has a green check mark, you are ready to deploy.

![The completed Ghost form, with a green check mark next to each component](../img/getting_started/existing_machines_completed_form.png)

## Deploy and open Ghost

1. Select **Deploy**. Unfurl Cloud opens the page for your deployment and shows the job log.

   ![The end of the completed Ghost form, with the Deploy button at the bottom right](../img/getting_started/existing_machines_deploy.png)

1. When the deployment finishes, select **Open Live App**.

<!-- SCREENSHOT: oc/doc/img/getting_started/deployment_result.png: deployment page of a finished Ghost deployment, with the Open Live App button -->

To find your deployment later, select **Dashboard** in the top bar, then select **Deployments** in the left sidebar.
