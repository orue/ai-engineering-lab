# MongoDB from your computer

MongoDB has no web page. You use **MongoDB Compass**, MongoDB's free desktop app, or `mongosh`, its shell. Both need this connection string:

```text
mongodb://admin:<password>@<server>:27017/?authSource=admin
```

The user and password are `MONGO_INITDB_ROOT_USERNAME` and `MONGO_INITDB_ROOT_PASSWORD` in `.env` on the server (`~/.config/containers/systemd/.env`). The user is `admin` unless you changed it. Each section below shows how to read the password.

Can't reach port 27017? Use the tunnel in your section and put `localhost` in place of `<server>`.

Downloads: [Compass](https://www.mongodb.com/try/download/compass) and [mongosh](https://www.mongodb.com/try/download/shell). Compass for Linux and Windows is x64 only: there is no ARM build. On an ARM Linux computer, use `mongosh`, which has ARM packages, or the tunnel and Compass on another computer.

## macOS

Read the password:

```bash
ssh <user>@<server> "grep ^MONGO_INITDB_ROOT_PASSWORD= ~/.config/containers/systemd/.env"
```

Install Compass with [Homebrew](https://brew.sh):

```bash
brew install --cask mongodb-compass
```

Or download the `.dmg` from the Compass page: the Apple silicon (arm64) build for M-series Macs, the Intel (x64) one for older Macs. Open it and drag MongoDB Compass into Applications.

Open it from Applications or Spotlight. If macOS says it was downloaded from the Internet, click **Open**. If it won't open at all, right-click it in Applications → **Open**. To keep it handy, right-click its Dock icon while it runs → **Options** → **Keep in Dock**.

`mongosh`, if you want the shell too:

```bash
brew install mongosh
```

```bash
mongosh "mongodb://admin:<password>@<server>:27017/?authSource=admin"
```

Tunnel, in Terminal. Leave it open:

```bash
ssh -N -L 27017:localhost:27017 <user>@<server>
```

## Windows

Read the password, in PowerShell:

```powershell
ssh <user>@<server> "grep ^MONGO_INITDB_ROOT_PASSWORD= ~/.config/containers/systemd/.env"
```

Install Compass:

```powershell
winget install MongoDB.Compass.Full
```

If winget can't find it, look up the current id with `winget search MongoDB.Compass`. Or download the `.exe` or `.msi` installer from the Compass page and run it.

The installer adds MongoDB Compass to the Start menu. For a desktop shortcut: right-click it in Start → **Open file location**, then right-click the shortcut there → **Send to** → **Desktop (create shortcut)**. To pin it to the taskbar, right-click it in Start → **Pin to taskbar**.

`mongosh`:

```powershell
winget install MongoDB.Shell
```

```powershell
mongosh "mongodb://admin:<password>@<server>:27017/?authSource=admin"
```

Tunnel, in PowerShell. Leave it open:

```powershell
ssh -N -L 27017:localhost:27017 <user>@<server>
```

## Debian

For Debian and Ubuntu. Read the password:

```bash
ssh <user>@<server> "grep ^MONGO_INITDB_ROOT_PASSWORD= ~/.config/containers/systemd/.env"
```

Download the `.deb` from the Compass page, then install it from the folder you saved it in:

```bash
sudo apt install ./mongodb-compass_<version>_amd64.deb
```

It shows up in the app menu as MongoDB Compass. To add it to favorites in GNOME, right-click it in the app grid → **Pin to Dash**. For a desktop icon:

```bash
cp /usr/share/applications/mongodb-compass.desktop ~/Desktop/
```

Then right-click the icon on the desktop → **Allow Launching**.

`mongosh`: download its `.deb` from the mongosh page (`amd64` or `arm64`), then:

```bash
sudo apt install ./mongodb-mongosh_<version>_amd64.deb
```

```bash
mongosh "mongodb://admin:<password>@<server>:27017/?authSource=admin"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 27017:localhost:27017 <user>@<server>
```

## Fedora

Read the password:

```bash
ssh <user>@<server> "grep ^MONGO_INITDB_ROOT_PASSWORD= ~/.config/containers/systemd/.env"
```

Download the `.rpm` from the Compass page, then install it from the folder you saved it in:

```bash
sudo dnf install ./mongodb-compass-<version>.x86_64.rpm
```

It shows up in the app menu as MongoDB Compass. To add it to favorites in GNOME, right-click it in the app grid → **Pin to Dash**. For a desktop icon:

```bash
cp /usr/share/applications/mongodb-compass.desktop ~/Desktop/
```

Then right-click the icon on the desktop → **Allow Launching**.

`mongosh`: download its `.rpm` from the mongosh page (`x86_64` or `aarch64`), then:

```bash
sudo dnf install ./mongodb-mongosh-<version>.x86_64.rpm
```

```bash
mongosh "mongodb://admin:<password>@<server>:27017/?authSource=admin"
```

Tunnel, in a terminal. Leave it open:

```bash
ssh -N -L 27017:localhost:27017 <user>@<server>
```

## First connection in Compass

1. Open Compass. Click **Add New Connection** at the bottom of the Connections sidebar (or **+** at its top, when there are connections already).
2. Paste the connection string, with the password in place of `<password>`.
3. Name it `AI-LAB`.
4. Click **Save & Connect**.

The connection stays in the sidebar; next time, click `AI-LAB`. You should see the `admin`, `config` and `local` databases. Compass shows the password in plain text when you edit the string; to hide it, use **Advanced Connection Options** → **Authentication** instead.
