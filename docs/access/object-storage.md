# Object storage from your computer

Garage has no web page. Use an S3 client with the address `http://<server>:3900`, region `garage` and path-style addressing.

## macOS

Read the key:

```bash
ssh <user>@<server> "grep ^S3_ACCESS_KEY_ID= ~/.config/containers/systemd/.env"
```

```bash
ssh <user>@<server> "grep ^S3_SECRET_ACCESS_KEY= ~/.config/containers/systemd/.env"
```

Install the AWS CLI:

```bash
brew install awscli
```

Set the key for this Terminal window, then list the buckets:

```bash
export AWS_ACCESS_KEY_ID=<key id>
export AWS_SECRET_ACCESS_KEY=<secret key>
export AWS_DEFAULT_REGION=garage
aws --endpoint-url http://<server>:3900 s3 ls
```

Tunnel, if the port isn't reachable:

```bash
ssh -N -L 3900:localhost:3900 <user>@<server>
```

## Windows

Read the key, in PowerShell:

```powershell
ssh <user>@<server> "grep ^S3_ACCESS_KEY_ID= ~/.config/containers/systemd/.env"
```

```powershell
ssh <user>@<server> "grep ^S3_SECRET_ACCESS_KEY= ~/.config/containers/systemd/.env"
```

Install the AWS CLI, then open a new PowerShell window:

```powershell
winget install Amazon.AWSCLI
```

```powershell
$env:AWS_ACCESS_KEY_ID = "<key id>"
$env:AWS_SECRET_ACCESS_KEY = "<secret key>"
$env:AWS_DEFAULT_REGION = "garage"
aws --endpoint-url http://<server>:3900 s3 ls
```

Tunnel, if the port isn't reachable:

```powershell
ssh -N -L 3900:localhost:3900 <user>@<server>
```

## Debian

Read the key:

```bash
ssh <user>@<server> "grep ^S3_ACCESS_KEY_ID= ~/.config/containers/systemd/.env"
```

```bash
ssh <user>@<server> "grep ^S3_SECRET_ACCESS_KEY= ~/.config/containers/systemd/.env"
```

Install the AWS CLI:

```bash
sudo apt install awscli
```

Set the key for this terminal window, then list the buckets:

```bash
export AWS_ACCESS_KEY_ID=<key id>
export AWS_SECRET_ACCESS_KEY=<secret key>
export AWS_DEFAULT_REGION=garage
aws --endpoint-url http://<server>:3900 s3 ls
```

Tunnel, if the port isn't reachable:

```bash
ssh -N -L 3900:localhost:3900 <user>@<server>
```

## Fedora

Read the key:

```bash
ssh <user>@<server> "grep ^S3_ACCESS_KEY_ID= ~/.config/containers/systemd/.env"
```

```bash
ssh <user>@<server> "grep ^S3_SECRET_ACCESS_KEY= ~/.config/containers/systemd/.env"
```

Install the AWS CLI:

```bash
sudo dnf install awscli2
```

Set the key for this terminal window, then list the buckets:

```bash
export AWS_ACCESS_KEY_ID=<key id>
export AWS_SECRET_ACCESS_KEY=<secret key>
export AWS_DEFAULT_REGION=garage
aws --endpoint-url http://<server>:3900 s3 ls
```

Tunnel, if the port isn't reachable:

```bash
ssh -N -L 3900:localhost:3900 <user>@<server>
```
