# PostgreSQL from your computer

The easiest way in is pgAdmin in a browser: `http://<server>:5050`. It needs nothing installed. Use a database client for port 5432.

## macOS

Read the passwords:

```bash
ssh <user>@<server> "grep ^PGADMIN_DEFAULT_PASSWORD= ~/.config/containers/systemd/.env"
```

```bash
ssh <user>@<server> "grep ^POSTGRES_PASSWORD= ~/.config/containers/systemd/.env"
```

Install `psql` with [Homebrew](https://brew.sh), then connect:

```bash
brew install libpq
```

```bash
"$(brew --prefix libpq)/bin/psql" -h <server> -p 5432 -U postgres -d ai_engineering_lab
```

Tunnel, if the ports aren't reachable. Then use `localhost` as the server:

```bash
ssh -N -L 5050:localhost:5050 -L 5432:localhost:5432 <user>@<server>
```

## Windows

Read the passwords, in PowerShell:

```powershell
ssh <user>@<server> "grep ^PGADMIN_DEFAULT_PASSWORD= ~/.config/containers/systemd/.env"
```

```powershell
ssh <user>@<server> "grep ^POSTGRES_PASSWORD= ~/.config/containers/systemd/.env"
```

For `psql`, install PostgreSQL 17. In its installer you only need the command line tools.

```powershell
winget install -i PostgreSQL.PostgreSQL.17
```

```powershell
& "C:\Program Files\PostgreSQL\17\bin\psql.exe" -h <server> -p 5432 -U postgres -d ai_engineering_lab
```

Tunnel, if the ports aren't reachable. Then use `localhost` as the server:

```powershell
ssh -N -L 5050:localhost:5050 -L 5432:localhost:5432 <user>@<server>
```

## Debian

Read the passwords:

```bash
ssh <user>@<server> "grep ^PGADMIN_DEFAULT_PASSWORD= ~/.config/containers/systemd/.env"
```

```bash
ssh <user>@<server> "grep ^POSTGRES_PASSWORD= ~/.config/containers/systemd/.env"
```

Install `psql`, then connect:

```bash
sudo apt install postgresql-client
```

```bash
psql -h <server> -p 5432 -U postgres -d ai_engineering_lab
```

Tunnel, if the ports aren't reachable. Then use `localhost` as the server:

```bash
ssh -N -L 5050:localhost:5050 -L 5432:localhost:5432 <user>@<server>
```

## Fedora

Read the passwords:

```bash
ssh <user>@<server> "grep ^PGADMIN_DEFAULT_PASSWORD= ~/.config/containers/systemd/.env"
```

```bash
ssh <user>@<server> "grep ^POSTGRES_PASSWORD= ~/.config/containers/systemd/.env"
```

Install `psql`, then connect:

```bash
sudo dnf install postgresql
```

```bash
psql -h <server> -p 5432 -U postgres -d ai_engineering_lab
```

Tunnel, if the ports aren't reachable. Then use `localhost` as the server:

```bash
ssh -N -L 5050:localhost:5050 -L 5432:localhost:5432 <user>@<server>
```
