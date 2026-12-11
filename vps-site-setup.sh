#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================================
# Native Ubuntu 24.04 VPS helper — CLI + web panel backend.
#
# Commands:
#   (none)           interactive menu
#   setup            one-command bootstrap: base stack + git/deploy key
#   panel            install the VPS Monitor web panel (port 9001)
#   all              setup + panel
#   detect [--json]  installed-stack detection
#   install <tool>   nginx|mariadb|postgresql|php|composer|git|node|python|certbot|all
#   site-add <domain> non-interactive site provisioning (arg or env vars, see usage)
#   deploy <domain>  run the site's deploy steps locally (same steps as CI)
#   cicd             GitHub Actions CI/CD preparation (non-interactive)
#
# site-add env vars: SITE_DOMAIN, SITE_TYPE (1-6 or auto), SITE_REPO_URL,
#   SITE_REPO_PATH, SITE_DB (mariadb|postgres|none), SITE_PUBLIC_REL,
#   SITE_APP_DIR, SITE_PORT, SITE_APP_USER, SITE_BACKEND_REL, SITE_DIST_REL,
#   SITE_API_PREFIX, SITE_NPM_SCRIPT, SITE_PYTHON_EXEC, GITHUB_REPO
#
# Run: sudo bash vps-site-setup.sh [command]
# ============================================================================

readonly SCRIPT_NAME="$(basename "$0")"
readonly NGINX_AVAILABLE="/etc/nginx/sites-available"
readonly NGINX_ENABLED="/etc/nginx/sites-enabled"
readonly WEB_ROOT="/var/www"
readonly SITES_META_DIR="/var/lib/vps-site-setup/sites"
readonly WORKFLOW_DIR="/root/github-workflows"
readonly DEPLOY_USER="deploy"
readonly PANEL_DIR="/opt/vps-panel"
readonly PANEL_CONF_DIR="/etc/vps-panel"
readonly PANEL_VAR_DIR="/var/lib/vps-panel"
readonly TOOLING_DIR="/opt/vps-site-setup"
readonly PANEL_PORT="${PANEL_PORT:-9001}"

NONINTERACTIVE="${NONINTERACTIVE:-0}"

# Defaults so save_site_meta can read them even when SITE_DB=none.
DB_ENGINE="none"; DB_NAME=""; DB_USER=""; DB_PASS=""

say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\n\033[1;33mWARNING: %s\033[0m\n' "$*" >&2; }
die()  { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
has()  { command -v "$1" >/dev/null 2>&1; }

need_root() { [[ "${EUID}" -eq 0 ]] || die "Run with sudo: sudo bash ${SCRIPT_NAME}"; }

confirm() {
  if [[ "$NONINTERACTIVE" == 1 ]]; then return 0; fi
  local prompt="${1:-Continue?}" answer
  read -r -p "${prompt} [y/N]: " answer
  [[ "$answer" =~ ^([yY]|[yY][eE][sS])$ ]]
}

# Ask for a value: env var wins (panel/non-interactive), else read, else default.
ask_var() {
  local name="$1" prompt="$2" default="${3:-}"
  # ${!name:-} needs its own statement: bash expands all words of a single local before assigning any.
  local val="${!name:-}"
  if [[ -n "$val" ]]; then printf '%s\n' "$val"; return; fi
  if [[ "$NONINTERACTIVE" == 1 ]]; then printf '%s\n' "$default"; return; fi
  read -r -p "${prompt}${default:+ [${default}]}: " val
  printf '%s\n' "${val:-$default}"
}

valid_hostname() {
  local h="$1"
  [[ ${#h} -le 253 ]] || return 1
  [[ "$h" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || return 1
  [[ "$h" != *".."* ]] || return 1
  [[ "$h" != .* && "$h" != *. ]] || return 1
  [[ ! "$h" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

valid_port() { [[ "$1" =~ ^[0-9]+$ ]] && (( "$1" >= 1 && "$1" <= 65535 )); }

detect_php_version() {
  if has php; then
    php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null
  else
    echo "8.3"
  fi
}

detect_ssh_port() {
  local p
  p="$(grep -E '^[[:space:]]*Port[[:space:]]+' /etc/ssh/sshd_config 2>/dev/null | awk '{print $2}' | head -n1)"
  echo "${p:-22}"
}

detect_public_ip() {
  curl -fsS --max-time 5 https://api.ipify.org 2>/dev/null \
    || hostname -I | awk '{print $1}'
}

# ----------------------------------------------------------------------------
# Stack detection (shared by CLI and panel)
# ----------------------------------------------------------------------------
jent() {
  local name="$1" bin="$2" ver_cmd="$3" installed="false" version=""
  if has "$bin"; then
    installed="true"
    version="$($ver_cmd 2>/dev/null | head -n1 | grep -oE '[0-9]+(\.[0-9]+)+' | head -n1 || true)"
  fi
  printf '"%s":{"installed":%s,"version":"%s"}' "$name" "$installed" "$version"
}

detect_stack() {
  local mode="${1:-}"
  if [[ "$mode" != "--json" ]]; then
    say "Installed stack"
    local name bin cmd
    while IFS='|' read -r name bin cmd; do
      if has "$bin"; then
        printf '  \033[1;32m[ok]\033[0m      %-10s %s\n' "$name" "$($cmd 2>/dev/null | head -n1)"
      else
        printf '  \033[1;31m[MISSING]\033[0m %s\n' "$name"
      fi
    done <<'EOF'
nginx|nginx|nginx -v
mariadb|mariadb|mariadb --version
postgresql|psql|psql --version
php|php|php -v
composer|composer|composer --version
git|git|git --version
node|node|node --version
npm|npm|npm --version
python|python3|python3 -V
certbot|certbot|certbot --version
EOF
    return
  fi

  printf '{'
  jent nginx nginx "nginx -v"; printf ','
  jent mariadb mariadb "mariadb --version"; printf ','
  jent postgresql psql "psql --version"; printf ','
  jent php php "php -v"; printf ','
  jent composer composer "composer --version"; printf ','
  jent git git "git --version"; printf ','
  jent node node "node --version"; printf ','
  jent npm npm "npm --version"; printf ','
  jent python python3 "python3 -V"; printf ','
  jent certbot certbot "certbot --version"
  local ufw="false" deploy_user="false"
  if has ufw && ufw status 2>/dev/null | grep -q "Status: active"; then ufw="true"; fi
  if id "$DEPLOY_USER" >/dev/null 2>&1; then deploy_user="true"; fi
  printf ',"extras":{"ufw_active":%s,"deploy_user":%s}' "$ufw" "$deploy_user"
  printf '}\n'
}

# Guess site type from repo files: 1 PHP/Laravel, 2 Node, 3 static build,
# 4 Vite+Node, 5 Laravel+Python, 6 Python.
detect_repo_type() {
  local d="$1" has_php=0 has_node=0 has_py=0
  [[ -f "$d/composer.json" ]] && has_php=1
  [[ -f "$d/package.json" ]] && has_node=1
  [[ -f "$d/requirements.txt" || -f "$d/pyproject.toml" ]] && has_py=1
  if (( has_php && has_py )); then echo 5; return; fi
  if (( has_php )); then echo 1; return; fi
  if (( has_py )); then echo 6; return; fi
  if (( has_node )); then
    if ls "$d"/vite.config.* >/dev/null 2>&1; then
      if [[ -d "$d/server" || -d "$d/backend" || -f "$d/server.js" ]]; then echo 4; else echo 3; fi
      return
    fi
    if ls "$d"/next.config.* >/dev/null 2>&1; then echo 2; return; fi
    if grep -qE '"build"[[:space:]]*:' "$d/package.json" 2>/dev/null; then echo 3; else echo 2; fi
    return
  fi
  echo 3
}

# ----------------------------------------------------------------------------
# Site metadata: persisted for workflow regeneration, panel and local deploys
# ----------------------------------------------------------------------------
save_site_meta() {
  local domain="$1" type="$2" site_dir="$3" app_dir="$4" public_dir="$5" \
        backend_dir="$6" python_dir="$7" service_name="$8" github_repo="$9" \
        db_engine="${10}" db_name="${11}" db_user="${12}" db_pass="${13}"
  install -d -m 750 "$SITES_META_DIR"
  local meta="${SITES_META_DIR}/${domain}.meta"
  {
    printf 'TYPE=%q\n' "$type"
    printf 'DOMAIN=%q\n' "$domain"
    printf 'SITE_DIR=%q\n' "$site_dir"
    printf 'APP_DIR=%q\n' "$app_dir"
    printf 'PUBLIC_DIR=%q\n' "$public_dir"
    printf 'BACKEND_DIR=%q\n' "$backend_dir"
    printf 'PYTHON_DIR=%q\n' "$python_dir"
    printf 'SERVICE_NAME=%q\n' "$service_name"
    printf 'PHP_VERSION=%q\n' "$(detect_php_version)"
    printf 'BRANCH=%q\n' "main"
    printf 'GITHUB_REPO=%q\n' "$github_repo"
    printf 'DB_ENGINE=%q\n' "$db_engine"
    printf 'DB_NAME=%q\n' "$db_name"
    printf 'DB_USER=%q\n' "$db_user"
    printf 'DB_PASS=%q\n' "$db_pass"
  } > "$meta"
  chmod 640 "$meta"
}

# ----------------------------------------------------------------------------
# Workflow generator: called by add_site (per site) and prepare_cicd (bulk)
# ----------------------------------------------------------------------------
generate_workflow_for_site() {
  local domain="$1" type="$2"
  local site_dir="${3:-}" app_dir="${4:-}" public_dir="${5:-}"
  local backend_dir="${6:-}" python_dir="${7:-}" service_name="${8:-}"
  local php_version; php_version="$(detect_php_version)"

  [[ -n "$domain" && -n "$type" ]] || { warn "generate_workflow_for_site: missing domain/type"; return; }
  install -d -m 700 "$WORKFLOW_DIR"
  local wf="${WORKFLOW_DIR}/${domain}-deploy.yml"

  case "$type" in
    1) cat > "$wf" <<YAML
name: Deploy ${domain} (Laravel)

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Deploy via SSH
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: \${{ secrets.VPS_HOST }}
          username: \${{ secrets.VPS_USER }}
          key: \${{ secrets.VPS_SSH_KEY }}
          port: \${{ secrets.VPS_PORT || 22 }}
          script: |
            set -e
            cd ${site_dir}
            git pull origin main
            composer install --no-dev --optimize-autoloader
            php artisan migrate --force
            php artisan config:cache
            php artisan route:cache
            php artisan view:cache
            sudo chown -R www-data:www-data ${site_dir}/storage ${site_dir}/bootstrap/cache
            sudo systemctl reload php${php_version}-fpm
YAML
      ;;
    2) cat > "$wf" <<YAML
name: Deploy ${domain} (Node.js)

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Deploy via SSH
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: \${{ secrets.VPS_HOST }}
          username: \${{ secrets.VPS_USER }}
          key: \${{ secrets.VPS_SSH_KEY }}
          port: \${{ secrets.VPS_PORT || 22 }}
          script: |
            set -e
            cd ${app_dir}
            git pull origin main
            npm ci --omit=dev
            # Uncomment if you have a build step:
            # npm run build
            sudo systemctl restart ${service_name}
YAML
      ;;
    3) cat > "$wf" <<YAML
name: Deploy ${domain} (static)

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Deploy via SSH
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: \${{ secrets.VPS_HOST }}
          username: \${{ secrets.VPS_USER }}
          key: \${{ secrets.VPS_SSH_KEY }}
          port: \${{ secrets.VPS_PORT || 22 }}
          script: |
            set -e
            cd ${site_dir}
            git pull origin main
            npm ci
            npm run build
            sudo chown -R www-data:www-data ${public_dir}
YAML
      ;;
    4) cat > "$wf" <<YAML
name: Deploy ${domain} (Vite + Node.js)

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Deploy via SSH
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: \${{ secrets.VPS_HOST }}
          username: \${{ secrets.VPS_USER }}
          key: \${{ secrets.VPS_SSH_KEY }}
          port: \${{ secrets.VPS_PORT || 22 }}
          script: |
            set -e
            cd ${app_dir}
            git pull origin main
            npm ci
            npm run build
            sudo chown -R www-data:www-data ${public_dir}
            cd ${backend_dir}
            npm ci --omit=dev
            # Add any backend build step here
            sudo systemctl restart ${service_name}
YAML
      ;;
    5) cat > "$wf" <<YAML
name: Deploy ${domain} (Laravel + Python)

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Deploy via SSH
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: \${{ secrets.VPS_HOST }}
          username: \${{ secrets.VPS_USER }}
          key: \${{ secrets.VPS_SSH_KEY }}
          port: \${{ secrets.VPS_PORT || 22 }}
          script: |
            set -e
            cd ${app_dir}
            git pull origin main
            composer install --no-dev --optimize-autoloader
            php artisan migrate --force
            php artisan config:cache
            php artisan route:cache
            php artisan view:cache
            sudo chown -R www-data:www-data ${app_dir}/storage ${app_dir}/bootstrap/cache
            sudo systemctl reload php${php_version}-fpm
            cd ${python_dir}
            ./venv/bin/pip install -r requirements.txt
            sudo systemctl restart ${service_name}
YAML
      ;;
    6) cat > "$wf" <<YAML
name: Deploy ${domain} (Python)

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Deploy via SSH
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: \${{ secrets.VPS_HOST }}
          username: \${{ secrets.VPS_USER }}
          key: \${{ secrets.VPS_SSH_KEY }}
          port: \${{ secrets.VPS_PORT || 22 }}
          script: |
            set -e
            cd ${app_dir}
            git pull origin main
            ./venv/bin/pip install -r requirements.txt
            sudo systemctl restart ${service_name}
YAML
      ;;
    *) warn "generate_workflow_for_site: unknown type '${type}', skipping"; return ;;
  esac

  chmod 600 "$wf"
  say "GitHub Actions workflow written: ${wf}"
  printf '  Copy it into your repo at: .github/workflows/deploy.yml\n'
  printf '  Then commit + merge to main to trigger the first deployment.\n'
}

# ----------------------------------------------------------------------------
# Git + deploy user + SSH deploy key (greenfield step 1)
# ----------------------------------------------------------------------------
setup_git() {
  say "Git setup"
  has git || apt-get install -y git

  if ! id "$DEPLOY_USER" >/dev/null 2>&1; then
    adduser --disabled-password --gecos "" "$DEPLOY_USER"
    usermod -aG www-data "$DEPLOY_USER"
    say "Created user ${DEPLOY_USER} (added to www-data group)"
  fi

  install -d -m 700 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "/home/${DEPLOY_USER}/.ssh"
  local key="/home/${DEPLOY_USER}/.ssh/id_ed25519"
  if [[ ! -s "$key" ]]; then
    sudo -u "$DEPLOY_USER" ssh-keygen -t ed25519 -N "" -f "$key" -C "vps-deploy-$(hostname -s)" >/dev/null
  fi

  printf '\n\033[1;32mDeploy public key — add it on GitHub (repo Deploy keys, or account SSH keys):\033[0m\n'
  printf '%s\n' "$(cat "${key}.pub")"
}

# ----------------------------------------------------------------------------
# Per-site database provisioning (engine: mariadb | postgres)
# Sets DB_ENGINE DB_NAME DB_USER DB_PASS.
# ----------------------------------------------------------------------------
provision_db() {
  local domain="$1" engine="$2"
  DB_ENGINE="none"; DB_NAME=""; DB_USER=""; DB_PASS=""
  [[ "$engine" == "mariadb" || "$engine" == "postgres" ]] || return 0
  DB_ENGINE="$engine"
  DB_NAME="$(printf '%s' "$domain" | tr '.-' '__' | cut -c1-48)"
  DB_USER="${DB_NAME:0:32}"
  DB_PASS="$(openssl rand -hex 16)"

  if [[ "$engine" == "mariadb" ]]; then
    mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`$DB_NAME\`;
CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON \`$DB_NAME\`.* TO '$DB_USER'@'localhost';
FLUSH PRIVILEGES;
SQL
  else
    sudo -u postgres psql -v ON_ERROR_STOP=1 <<SQL
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$DB_USER') THEN
    CREATE ROLE $DB_USER LOGIN PASSWORD '$DB_PASS';
  ELSE
    ALTER ROLE $DB_USER LOGIN PASSWORD '$DB_PASS';
  END IF;
END \$\$;
SQL
    if ! sudo -u postgres psql -tc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'" | grep -q 1; then
      sudo -u postgres createdb -O "$DB_USER" "$DB_NAME"
    fi
  fi
  say "Database ready: ${DB_NAME} (user ${DB_USER})"
}

# ----------------------------------------------------------------------------
# 1. Base stack installation (MariaDB + PostgreSQL, not MySQL Community)
# ----------------------------------------------------------------------------
install_base_stack() {
  say "Updating apt and installing the native web stack"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get upgrade -y

  # MariaDB and MySQL Community packages conflict on Ubuntu (shared socket,
  # data dir, port, and config). Purge MySQL if a previous run pulled it in.
  if dpkg -l 2>/dev/null | grep -qE '^ii[[:space:]]+mysql-(server|client|community)'; then
    warn "MySQL Community packages detected. Removing them (data dir preserved)."
    apt-get remove --purge -y mysql-server mysql-client \
      mysql-community-server mysql-community-client 2>/dev/null || true
    apt-get autoremove -y
    apt-get autoclean
  fi

  apt-get install -y \
    nginx mariadb-server mariadb-client \
    postgresql postgresql-client \
    php8.3-fpm php8.3-cli php8.3-common php8.3-mysql \
    php8.3-curl php8.3-mbstring php8.3-xml php8.3-zip \
    php8.3-bcmath php8.3-intl php8.3-gd php8.3-opcache \
    composer git unzip curl ca-certificates gnupg ufw \
    certbot python3-certbot-nginx \
    python3 python3-venv python3-pip

  systemctl enable --now nginx mariadb postgresql php8.3-fpm

  if ! has node; then
    warn "Node.js is not installed. The next step uses the NodeSource setup script for Node.js 24."
    if confirm "Download and run the NodeSource Node.js 24 repository setup script?"; then
      curl -fsSL https://deb.nodesource.com/setup_24.x -o /tmp/nodesource_setup.sh
      if [[ "$NONINTERACTIVE" != 1 ]]; then less /tmp/nodesource_setup.sh || true; fi
      bash /tmp/nodesource_setup.sh
      apt-get install -y nodejs
    else
      warn "Skipped Node.js. Install an LTS version before creating Node sites."
    fi
  fi

  setup_git

  say "Base stack installation finished"
  nginx -v
  php -v | head -n 2
  mariadb --version
  psql --version
  if has node; then node --version; npm --version; fi
  python3 --version

  warn "Firewall was not enabled automatically to avoid locking you out. After confirming SSH access, run: ufw allow OpenSSH && ufw allow 'Nginx Full' && ufw enable"
  warn "Run mariadb-secure-installation and configure off-server backups before production use."
}

# ----------------------------------------------------------------------------
# Single-tool installer (panel "install missing" buttons)
# ----------------------------------------------------------------------------
install_tool() {
  local tool="${1:-}"
  export DEBIAN_FRONTEND=noninteractive
  case "$tool" in
    nginx)      apt-get update -qq; apt-get install -y nginx; systemctl enable --now nginx ;;
    mariadb)    apt-get update -qq; apt-get install -y mariadb-server mariadb-client; systemctl enable --now mariadb ;;
    postgresql) apt-get update -qq; apt-get install -y postgresql postgresql-client; systemctl enable --now postgresql ;;
    php)        apt-get update -qq
                apt-get install -y php8.3-fpm php8.3-cli php8.3-common php8.3-mysql \
                  php8.3-curl php8.3-mbstring php8.3-xml php8.3-zip \
                  php8.3-bcmath php8.3-intl php8.3-gd php8.3-opcache
                systemctl enable --now php8.3-fpm ;;
    composer)   apt-get update -qq; apt-get install -y composer ;;
    git)        apt-get update -qq; apt-get install -y git ;;
    node|npm)   if has node; then say "Node.js already installed: $(node --version)"; return 0; fi
                curl -fsSL https://deb.nodesource.com/setup_24.x -o /tmp/nodesource_setup.sh
                bash /tmp/nodesource_setup.sh
                apt-get install -y nodejs ;;
    python)     apt-get update -qq; apt-get install -y python3 python3-venv python3-pip ;;
    certbot)    apt-get update -qq; apt-get install -y certbot python3-certbot-nginx ;;
    all)        install_base_stack ;;
    *) die "Unknown tool '${tool}'. Use: nginx mariadb postgresql php composer git node python certbot all" ;;
  esac
  say "install ${tool}: done"
}

# ----------------------------------------------------------------------------
# 2. Site types (1-6)
# ----------------------------------------------------------------------------
choose_site_type() {
  # Menu goes to stderr: stdout carries only the selected type.
  printf '\nChoose application type:\n' >&2
  printf '  1) PHP / Laravel only (PHP-FPM)\n' >&2
  printf '  2) Node.js standalone (Nginx reverse proxy + systemd)\n' >&2
  printf '  3) Static frontend only (Vue/React/Vite build served by Nginx)\n' >&2
  printf '  4) Vite frontend + Node.js backend in same project (SPA + API)\n' >&2
  printf '  5) Laravel + Python service in same project (PHP app + Python sidecar)\n' >&2
  printf '  6) Python standalone (Nginx reverse proxy + systemd)\n' >&2
  printf '  auto) detect from a cloned repo\n' >&2
  ask_var SITE_TYPE "Selection [1-6|auto]" "auto"
}

clone_repo() {
  local site_dir="$1" url="$2"
  mkdir -p "$site_dir"
  if [[ -n "$(ls -A "$site_dir" 2>/dev/null)" ]]; then
    warn "Directory ${site_dir} is not empty; skipping clone."
    return 0
  fi
  chown "$DEPLOY_USER":"$DEPLOY_USER" "$site_dir"
  say "Cloning ${url} as ${DEPLOY_USER}"
  if ! sudo -u "$DEPLOY_USER" git clone "$url" "$site_dir"; then
    die "git clone failed as ${DEPLOY_USER}. Is the deploy key (option: setup) added to the repo, and is the URL reachable from the VPS?"
  fi
  chgrp -R www-data "$site_dir" 2>/dev/null || true
}

# Web-served dirs: deploy owns (so git pull works), www-data group reads.
# setgid on dirs keeps new files in the www-data group after future pulls.
fix_web_ownership() {
  local dir="$1"
  chown -R "$DEPLOY_USER":www-data "$dir"
  find "$dir" -type d -exec chmod 2750 {} \;
  find "$dir" -type f -exec chmod 640 {} \;
}

# Resolve the site domain: positional argument wins, then SITE_DOMAIN env var.
resolve_site_domain() {
  local domain="${1:-}"
  [[ -n "$domain" ]] || domain="$(ask_var SITE_DOMAIN "Enter full hostname (e.g. example.com or api.example.com)" "")"
  printf '%s\n' "${domain,,}"
}

add_site() {
  local domain type site_dir="" public_dir="" conf_file enabled_file
  local php_socket="/run/php/php8.3-fpm.sock"
  local port service_name app_user app_dir
  local public_rel backend_rel backend_dir="" dist_rel api_prefix proxy_target npm_script
  local python_rel python_dir="" python_exec npm_path
  local github_repo db_engine db_name="" db_user="" db_pass=""
  local cloned=0

  domain="$(resolve_site_domain "${1:-}")"
  [[ -n "$domain" ]] || die "No domain supplied.
Usage: ${SCRIPT_NAME} site-add <domain>
   or: sudo SITE_DOMAIN=example.com bash ${SCRIPT_NAME} site-add
   (sudo drops exported env vars, so pass SITE_DOMAIN after sudo)"
  valid_hostname "$domain" || die "Invalid hostname: $domain"

  conf_file="${NGINX_AVAILABLE}/${domain}"
  enabled_file="${NGINX_ENABLED}/${domain}"

  [[ ! -e "$conf_file" && ! -e "$enabled_file" ]] \
    || die "A site config already exists for ${domain}. Remove it first if you intend to replace it."

  type="$(choose_site_type)"
  site_dir="${WEB_ROOT}/${domain}"
  public_dir="${site_dir}/public"

  if [[ "$type" == "auto" ]]; then
    local repo_path="${SITE_REPO_PATH:-$site_dir}"
    if [[ -n "${SITE_REPO_URL:-}" && -d "$site_dir" && -z "$(ls -A "$site_dir" 2>/dev/null)" ]]; then
      clone_repo "$site_dir" "$SITE_REPO_URL"; cloned=1
    fi
    [[ -d "$repo_path" ]] || die "auto type needs a repo: set SITE_REPO_URL or SITE_REPO_PATH."
    type="$(detect_repo_type "$repo_path")"
    say "Detected application type: ${type}"
  fi
  [[ "$type" =~ ^[1-6]$ ]] || die "Invalid application type: ${type}."

  if [[ -n "${SITE_REPO_URL:-}" && "$cloned" == 0 ]]; then
    clone_repo "$site_dir" "$SITE_REPO_URL"
  fi

  case "$type" in
    1)  # PHP / Laravel only
      say "Creating PHP/Laravel site for ${domain}"
      public_rel="$(ask_var SITE_PUBLIC_REL "PHP document root relative to ${site_dir}" "public")"
      [[ "$public_rel" != /* && "$public_rel" != *".."* ]] || die "Document root must be a safe relative path."
      public_dir="${site_dir}/${public_rel}"

      mkdir -p "$public_dir"
      [[ -e "${public_dir}/index.php" ]] || cat > "${public_dir}/index.php" <<'PHP'
<?php
http_response_code(200);
header('Content-Type: text/plain; charset=utf-8');
echo "PHP-FPM is working.\n";
PHP
      fix_web_ownership "$site_dir"
      if [[ -d "${site_dir}/storage" ]]; then
        chown -R www-data:www-data "${site_dir}/storage" "${site_dir}/bootstrap/cache" 2>/dev/null || true
        chmod -R 770 "${site_dir}/storage" "${site_dir}/bootstrap/cache" 2>/dev/null || true
      fi

      cat > "$conf_file" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${domain};
    root ${public_dir};
    index index.php index.html;
    access_log /var/log/nginx/${domain}.access.log;
    error_log  /var/log/nginx/${domain}.error.log;
    location / { try_files \$uri \$uri/ /index.php?\$query_string; }
    location ~ \\.php$ {
        try_files \$uri =404;
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:${php_socket};
    }
    location ~ /\.(?!well-known).* { deny all; }
}
NGINX
      warn "Laravel: set APP_URL=https://${domain} and DB credentials in ${site_dir}/.env"
      ;;

    2)  # Node.js standalone
      say "Creating Node.js reverse-proxy site for ${domain}"
      app_dir="$(ask_var SITE_APP_DIR "Node.js app directory" "$site_dir")"
      [[ "$app_dir" == /var/www/* ]] || die "App directory must be under /var/www."
      port="$(ask_var SITE_PORT "Local Node.js port" "3001")"
      valid_port "$port" || die "Invalid port."
      app_user="$(ask_var SITE_APP_USER "Linux user to run app" "$DEPLOY_USER")"
      id "$app_user" >/dev/null 2>&1 || die "User '${app_user}' does not exist."
      has npm || die "npm is not installed."

      mkdir -p "$app_dir"; chown "$app_user":"$app_user" "$app_dir"
      service_name="node-$(echo "$domain" | tr '.-' '--')"
      npm_path="$(command -v npm)"

      cat > "$conf_file" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${domain};
    access_log /var/log/nginx/${domain}.access.log;
    error_log  /var/log/nginx/${domain}.error.log;
    location / {
        proxy_pass http://127.0.0.1:${port};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
NGINX
      cat > "/etc/systemd/system/${service_name}.service" <<UNIT
[Unit]
Description=Node.js application for ${domain}
After=network.target
[Service]
Type=simple
User=${app_user}
WorkingDirectory=${app_dir}
Environment=NODE_ENV=production
Environment=PORT=${port}
ExecStart=${npm_path} start
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
      systemctl daemon-reload
      warn "Created ${service_name}.service. It will fail until ${app_dir}/package.json exists."
      warn "After deploy: systemctl enable --now ${service_name}"
      ;;

    3)  # Static frontend (Vue/React/Vite build output)
      say "Creating static frontend site for ${domain}"
      local dist_default="dist"
      [[ -d "${site_dir}/build" && ! -d "${site_dir}/dist" ]] && dist_default="build"
      dist_rel="$(ask_var SITE_DIST_REL "Build output directory relative to ${site_dir}" "$dist_default")"
      [[ "$dist_rel" != /* && "$dist_rel" != *".."* ]] || die "Build output must be a safe relative path."
      public_dir="${site_dir}/${dist_rel}"
      mkdir -p "$public_dir"
      [[ -e "${public_dir}/index.html" ]] || cat > "${public_dir}/index.html" <<HTML
<!doctype html><html><head><meta charset="utf-8"><title>${domain}</title></head>
<body><h1>${domain} is ready</h1><p>Upload your built frontend files here.</p></body></html>
HTML
      fix_web_ownership "$site_dir"

      cat > "$conf_file" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${domain};
    root ${public_dir};
    index index.html;
    access_log /var/log/nginx/${domain}.access.log;
    error_log  /var/log/nginx/${domain}.error.log;
    location / { try_files \$uri \$uri/ /index.html; }
    location ~ /\.(?!well-known).* { deny all; }
}
NGINX
      warn "Panel Deploy button runs: npm ci && npm run build in ${site_dir}."
      ;;

    4)  # Vite + Node.js
      say "Creating Vite + Node.js site for ${domain}"
      app_dir="$(ask_var SITE_APP_DIR "Vite project root" "$site_dir")"
      [[ "$app_dir" == /var/www/* ]] || die "Project root must be under /var/www."
      backend_rel="$(ask_var SITE_BACKEND_REL "Node.js backend subfolder" "server")"
      [[ -n "$backend_rel" && "$backend_rel" != /* && "$backend_rel" != *".."* ]] || die "Backend subfolder must be a safe relative path."
      backend_dir="${app_dir}/${backend_rel}"
      dist_rel="$(ask_var SITE_DIST_REL "Vite build output directory" "dist")"
      public_dir="${app_dir}/${dist_rel}"
      api_prefix="$(ask_var SITE_API_PREFIX "API URL prefix" "/api")"
      [[ "$api_prefix" == /* ]] || die "API prefix must start with /"
      api_prefix="${api_prefix%/}"
      port="$(ask_var SITE_PORT "Local Node.js port" "3001")"
      valid_port "$port" || die "Invalid port."
      app_user="$(ask_var SITE_APP_USER "Linux user" "$DEPLOY_USER")"
      id "$app_user" >/dev/null 2>&1 || die "User '${app_user}' does not exist."
      has npm || die "npm is not installed."
      npm_script="$(ask_var SITE_NPM_SCRIPT "npm start script" "start")"

      proxy_target="http://127.0.0.1:${port}"
      if [[ "$NONINTERACTIVE" == 1 ]]; then
        proxy_target="http://127.0.0.1:${port}/"
      else
        confirm "Strip '${api_prefix}' prefix before forwarding to Node?" && proxy_target="http://127.0.0.1:${port}/"
      fi

      mkdir -p "$app_dir" "$backend_dir" "$public_dir"
      chown -R "$app_user":"$app_user" "$app_dir"
      chmod -R a+rX "$public_dir" 2>/dev/null || true
      service_name="node-$(echo "$domain" | tr '.-' '--')"
      npm_path="$(command -v npm)"

      cat > "$conf_file" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${domain};
    root ${public_dir};
    index index.html;
    access_log /var/log/nginx/${domain}.access.log;
    error_log  /var/log/nginx/${domain}.error.log;
    location ${api_prefix} {
        proxy_pass ${proxy_target};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
    }
    location / { try_files \$uri \$uri/ /index.html; }
    location ~ /\.(?!well-known).* { deny all; }
}
NGINX
      cat > "/etc/systemd/system/${service_name}.service" <<UNIT
[Unit]
Description=Vite + Node.js application for ${domain}
After=network.target
[Service]
Type=simple
User=${app_user}
WorkingDirectory=${backend_dir}
Environment=NODE_ENV=production
Environment=PORT=${port}
ExecStart=${npm_path} run ${npm_script}
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
      systemctl daemon-reload
      printf '  Project root  : %s\n  Frontend dist : %s\n  Node backend  : %s\n  Systemd unit  : %s\n' \
        "$app_dir" "$public_dir" "$backend_dir" "$service_name"
      ;;

    5)  # Laravel + Python
      say "Creating Laravel + Python site for ${domain}"
      app_dir="$(ask_var SITE_APP_DIR "Laravel project root" "$site_dir")"
      [[ "$app_dir" == /var/www/* ]] || die "Project root must be under /var/www."
      public_rel="$(ask_var SITE_PUBLIC_REL "PHP document root" "public")"
      public_dir="${app_dir}/${public_rel}"
      python_rel="$(ask_var SITE_PYTHON_REL "Python service subfolder" "python")"
      python_dir="${app_dir}/${python_rel}"
      api_prefix="$(ask_var SITE_API_PREFIX "URL prefix for Python" "/python")"
      [[ "$api_prefix" == /* ]] || die "Python prefix must start with /"
      api_prefix="${api_prefix%/}"
      port="$(ask_var SITE_PORT "Local Python port" "8000")"
      valid_port "$port" || die "Invalid port."
      app_user="$(ask_var SITE_APP_USER "Linux user" "$DEPLOY_USER")"
      id "$app_user" >/dev/null 2>&1 || die "User '${app_user}' does not exist."
      python_exec="$(ask_var SITE_PYTHON_EXEC "ExecStart command" "python3 -m uvicorn main:app --host 127.0.0.1 --port ${port}")"

      proxy_target="http://127.0.0.1:${port}"
      if [[ "$NONINTERACTIVE" == 1 ]]; then
        proxy_target="http://127.0.0.1:${port}/"
      else
        confirm "Strip '${api_prefix}' prefix before forwarding to Python?" && proxy_target="http://127.0.0.1:${port}/"
      fi

      mkdir -p "$public_dir" "$python_dir"
      [[ -e "${public_dir}/index.php" ]] || cat > "${public_dir}/index.php" <<'PHP'
<?php http_response_code(200); header('Content-Type: text/plain');
echo "PHP-FPM is working.\n";
PHP
      fix_web_ownership "$app_dir"
      if [[ -d "${app_dir}/storage" ]]; then
        chown -R www-data:www-data "${app_dir}/storage" "${app_dir}/bootstrap/cache" 2>/dev/null || true
        chmod -R 770 "${app_dir}/storage" "${app_dir}/bootstrap/cache" 2>/dev/null || true
      fi
      chown -R "$app_user":"$app_user" "$python_dir"
      service_name="python-$(echo "$domain" | tr '.-' '--')"

      cat > "$conf_file" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${domain};
    root ${public_dir};
    index index.php index.html;
    access_log /var/log/nginx/${domain}.access.log;
    error_log  /var/log/nginx/${domain}.error.log;
    location ${api_prefix} {
        proxy_pass ${proxy_target};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
    }
    location / { try_files \$uri \$uri/ /index.php?\$query_string; }
    location ~ \\.php$ {
        try_files \$uri =404;
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:${php_socket};
    }
    location ~ /\.(?!well-known).* { deny all; }
}
NGINX
      cat > "/etc/systemd/system/${service_name}.service" <<UNIT
[Unit]
Description=Python service for ${domain}
After=network.target
[Service]
Type=simple
User=${app_user}
WorkingDirectory=${python_dir}
Restart=on-failure
RestartSec=5
ExecStart=${python_exec}
[Install]
WantedBy=multi-user.target
UNIT
      systemctl daemon-reload
      warn "Create the venv before starting: cd ${python_dir} && python3 -m venv venv && ./venv/bin/pip install -r requirements.txt"
      warn "Then: systemctl enable --now ${service_name}"
      ;;

    6)  # Python standalone
      say "Creating Python standalone site for ${domain}"
      app_dir="$(ask_var SITE_APP_DIR "Python app directory" "$site_dir")"
      [[ "$app_dir" == /var/www/* ]] || die "App directory must be under /var/www."
      port="$(ask_var SITE_PORT "Local Python port" "8000")"
      valid_port "$port" || die "Invalid port."
      app_user="$(ask_var SITE_APP_USER "Linux user" "$DEPLOY_USER")"
      id "$app_user" >/dev/null 2>&1 || die "User '${app_user}' does not exist."
      python_exec="$(ask_var SITE_PYTHON_EXEC "ExecStart command" "python3 -m uvicorn main:app --host 127.0.0.1 --port ${port}")"

      mkdir -p "$app_dir"; chown "$app_user":"$app_user" "$app_dir"
      service_name="python-$(echo "$domain" | tr '.-' '--')"

      cat > "$conf_file" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${domain};
    access_log /var/log/nginx/${domain}.access.log;
    error_log  /var/log/nginx/${domain}.error.log;
    location / {
        proxy_pass http://127.0.0.1:${port};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
NGINX
      cat > "/etc/systemd/system/${service_name}.service" <<UNIT
[Unit]
Description=Python application for ${domain}
After=network.target
[Service]
Type=simple
User=${app_user}
WorkingDirectory=${app_dir}
Restart=on-failure
RestartSec=5
ExecStart=${python_exec}
[Install]
WantedBy=multi-user.target
UNIT
      systemctl daemon-reload
      warn "Create the venv before starting: cd ${app_dir} && python3 -m venv venv && ./venv/bin/pip install -r requirements.txt"
      warn "Then: systemctl enable --now ${service_name}"
      ;;
  esac

  ln -s "$conf_file" "$enabled_file"
  if nginx -t; then
    systemctl reload nginx
  else
    rm -f "$enabled_file"
    die "Nginx validation failed. Removed enabled symlink; inspect ${conf_file}."
  fi

  say "Nginx site enabled: ${domain}"
  printf 'Config: %s\n' "$conf_file"

  # --- Database provisioning (per-site DB + user, printed once) ---
  db_engine="$(ask_var SITE_DB "Database engine for this site [mariadb|postgres|none]" "none")"
  if [[ "$db_engine" != "none" ]]; then
    provision_db "$domain" "$db_engine"
    printf '\n\033[1;32mDatabase credentials (saved to %s/%s.meta, shown once):\033[0m\n' "$SITES_META_DIR" "$domain"
    printf '  host: 127.0.0.1  database: %s  user: %s  password: %s\n' "$DB_NAME" "$DB_USER" "$DB_PASS"
    if [[ "$type" == "1" && -f "${site_dir}/.env" ]] && ! grep -q '^DB_DATABASE=' "${site_dir}/.env" 2>/dev/null; then
      {
        printf '\nDB_CONNECTION=mysql\nDB_HOST=127.0.0.1\nDB_PORT=3306\nDB_DATABASE=%s\nDB_USERNAME=%s\nDB_PASSWORD=%s\n' "$DB_NAME" "$DB_USER" "$DB_PASS"
      } >> "${site_dir}/.env"
      chgrp -R www-data "${site_dir}/.env" 2>/dev/null || true
      chmod 640 "${site_dir}/.env" 2>/dev/null || true
      say "DB credentials appended to ${site_dir}/.env"
    fi
  fi

  # --- Persist metadata + generate the GitHub Actions workflow for this site ---
  github_repo="$(ask_var GITHUB_REPO "GitHub repo owner/name (optional, for CI/CD mirror)" "")"
  save_site_meta "$domain" "$type" "$site_dir" "${app_dir:-}" "${public_dir:-}" \
                 "${backend_dir:-}" "${python_dir:-}" "${service_name:-}" \
                 "$github_repo" "$DB_ENGINE" "$DB_NAME" "$DB_USER" "$DB_PASS"
  generate_workflow_for_site "$domain" "$type" \
    "${site_dir:-}" "${app_dir:-}" "${public_dir:-}" \
    "${backend_dir:-}" "${python_dir:-}" "${service_name:-}"

  if [[ "$NONINTERACTIVE" == 1 ]]; then
    warn "HTTPS skipped in non-interactive mode. After DNS is correct: sudo certbot --nginx -d ${domain}"
  elif has certbot && confirm "Attempt HTTPS certificate setup for ${domain}?"; then
    certbot --nginx -d "$domain"
  else
    warn "HTTPS skipped. After DNS is correct: sudo certbot --nginx -d ${domain}"
  fi

  printf '\nNext checks:\n  sudo nginx -t\n  curl -I http://%s\n  sudo tail -n 100 /var/log/nginx/%s.error.log\n' "$domain" "$domain"
}

# ----------------------------------------------------------------------------
# 3. List enabled sites
# ----------------------------------------------------------------------------
list_sites() {
  say "Enabled Nginx sites"
  find "$NGINX_ENABLED" -maxdepth 1 -type l -printf '%f -> %l\n' 2>/dev/null || true
}

# ----------------------------------------------------------------------------
# Local deploy: same steps as the generated GitHub Actions workflow,
# executed on the VPS as the deploy user.
# ----------------------------------------------------------------------------
deploy_local_site() {
  local domain="$1"
  local meta="${SITES_META_DIR}/${domain}.meta"
  [[ -r "$meta" ]] || die "No metadata for ${domain}. Is it a managed site?"
  need_root

  # shellcheck disable=SC1090
  ( set +u; source "$meta"
    branch="${BRANCH:-main}"
    say "Deploying ${domain} (branch ${branch}) as ${DEPLOY_USER}"
    case "${TYPE:-}" in
      1)
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${SITE_DIR}'; git pull --ff-only origin '${branch}'; composer install --no-dev --optimize-autoloader; php artisan migrate --force; php artisan config:cache; php artisan route:cache; php artisan view:cache"
        chown -R www-data:www-data "${SITE_DIR}/storage" "${SITE_DIR}/bootstrap/cache" 2>/dev/null || true
        systemctl reload "php${PHP_VERSION:-8.3}-fpm"
        ;;
      2)
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${APP_DIR}'; git pull --ff-only origin '${branch}'; npm ci --omit=dev"
        systemctl restart "${SERVICE_NAME}"
        ;;
      3)
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${SITE_DIR}'; git pull --ff-only origin '${branch}'; npm ci; npm run build"
        chgrp -R www-data "${SITE_DIR}" 2>/dev/null || true
        find "${SITE_DIR}" -type d -exec chmod g+rx {} \; 2>/dev/null || true
        ;;
      4)
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${APP_DIR}'; git pull --ff-only origin '${branch}'; npm ci; npm run build"
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${BACKEND_DIR}'; npm ci --omit=dev"
        systemctl restart "${SERVICE_NAME}"
        ;;
      5)
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${APP_DIR}'; git pull --ff-only origin '${branch}'; composer install --no-dev --optimize-autoloader; php artisan migrate --force; php artisan config:cache; php artisan route:cache; php artisan view:cache"
        chown -R www-data:www-data "${APP_DIR}/storage" "${APP_DIR}/bootstrap/cache" 2>/dev/null || true
        systemctl reload "php${PHP_VERSION:-8.3}-fpm"
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${PYTHON_DIR}'; [[ -d venv ]] || python3 -m venv venv; ./venv/bin/pip install -r requirements.txt"
        systemctl restart "${SERVICE_NAME}"
        ;;
      6)
        sudo -u "$DEPLOY_USER" -H bash -c "set -e; cd '${APP_DIR}'; git pull --ff-only origin '${branch}'; [[ -d venv ]] || python3 -m venv venv; ./venv/bin/pip install -r requirements.txt"
        systemctl restart "${SERVICE_NAME}"
        ;;
      *) die "Unknown site type '${TYPE:-}' for ${domain}." ;;
    esac
  )
  say "Deploy of ${domain} finished"
}

# ----------------------------------------------------------------------------
# 4. Prepare for GitHub Actions CI/CD (deploy user + sudoers + workflows)
# ----------------------------------------------------------------------------
prepare_cicd() {
  say "Preparing VPS for GitHub Actions CI/CD"

  # 1) Deploy user
  if ! id "$DEPLOY_USER" >/dev/null 2>&1; then
    adduser --disabled-password --gecos "" "$DEPLOY_USER"
    usermod -aG www-data "$DEPLOY_USER"
    say "Created user ${DEPLOY_USER} and added to www-data group"
  else
    say "User ${DEPLOY_USER} already exists; reusing it"
    usermod -aG www-data "$DEPLOY_USER" 2>/dev/null || true
  fi

  # 2) SSH directory + authorized_keys (empty, to be filled)
  install -d -m 700 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "/home/${DEPLOY_USER}/.ssh"
  local auth="/home/${DEPLOY_USER}/.ssh/authorized_keys"
  [[ -e "$auth" ]] || install -m 600 -o "$DEPLOY_USER" -g "$DEPLOY_USER" /dev/null "$auth"

  # 3) Sudoers drop-in: only the commands the generated workflows use.
  #    Wildcards allow dynamic service names (node-*, python-*). Tighten per-site
  #    if you prefer stricter controls.
  local php_version; php_version="$(detect_php_version)"
  local sudoers_file="/etc/sudoers.d/deploy-web"
  say "Writing sudoers drop-in: ${sudoers_file}"
  cat > "$sudoers_file" <<SUDOERS
# Managed by vps-site-setup.sh
# Allow the deploy user to run only the commands the GitHub Actions workflows need.
Cmnd_Alias WEB_DEPLOY = \\
    /bin/systemctl reload php${php_version}-fpm, \\
    /bin/systemctl restart php${php_version}-fpm, \\
    /bin/systemctl reload nginx, \\
    /bin/systemctl restart nginx, \\
    /bin/systemctl restart node-*, \\
    /bin/systemctl restart python-*, \\
    /bin/chown -R www-data\\:www-data /var/www/*

${DEPLOY_USER} ALL=(root) NOPASSWD: WEB_DEPLOY
SUDOERS
  chmod 440 "$sudoers_file"
  if ! visudo -cf "$sudoers_file" >/dev/null 2>&1; then
    warn "Sudoers validation failed. Removing ${sudoers_file}."
    rm -f "$sudoers_file"
  else
    say "Sudoers drop-in validated"
  fi

  # 4) Regenerate workflows for every tracked site
  install -d -m 700 "$WORKFLOW_DIR"
  if compgen -G "${SITES_META_DIR}/*.meta" > /dev/null; then
    say "Regenerating workflows for tracked sites"
    local meta
    for meta in "${SITES_META_DIR}"/*.meta; do
      # shellcheck disable=SC1090
      ( set +u; source "$meta"
        generate_workflow_for_site \
          "${DOMAIN:-}" "${TYPE:-}" "${SITE_DIR:-}" "${APP_DIR:-}" \
          "${PUBLIC_DIR:-}" "${BACKEND_DIR:-}" "${PYTHON_DIR:-}" "${SERVICE_NAME:-}"
      )
    done
  else
    warn "No sites tracked yet. Add a site with option 2, then re-run this option to generate its workflow."
  fi

  # 5) Detected environment
  local host_ip ssh_port
  host_ip="$(detect_public_ip)"
  ssh_port="$(detect_ssh_port)"

  # 6) Print the exact secrets + next steps
  printf '\n\033[1;32m=== GitHub Actions setup checklist ===\033[0m\n'
  printf '\n1. Generate a dedicated deploy key pair on YOUR LOCAL MACHINE:\n'
  printf '     ssh-keygen -t ed25519 -C "github-actions-deploy" -f ./deploy_key -N ""\n'
  printf '\n2. Paste the PUBLIC key into this file on the VPS:\n'
  printf '     %s\n' "$auth"
  printf '   Command:  sudo -u %s nano %s\n' "$DEPLOY_USER" "$auth"
  printf '\n3. Add these secrets in GitHub (Settings -> Secrets and variables -> Actions):\n'
  printf '     VPS_HOST     = %s\n' "${host_ip:-YOUR_VPS_IP}"
  printf '     VPS_USER     = %s\n' "$DEPLOY_USER"
  printf '     VPS_PORT     = %s\n' "$ssh_port"
  printf '     VPS_SSH_KEY  = <contents of ./deploy_key>\n'
  printf '\n4. Copy a workflow from here into your repo at .github/workflows/deploy.yml:\n'
  printf '     %s/<domain>-deploy.yml\n' "$WORKFLOW_DIR"
  printf '\n5. In your repo, make sure the deploy user can "git pull":\n'
  printf '   - Public repo: nothing to do.\n'
  printf '   - Private repo: add a separate deploy key (repo Settings -> Deploy keys),\n'
  printf '     save the private half to /home/%s/.ssh/id_ed25519, chmod 600.\n' "$DEPLOY_USER"
  printf '\n6. Test the SSH path locally (should print "%s"):\n' "$DEPLOY_USER"
  printf '     ssh -i ./deploy_key -p %s %s@%s whoami\n' "$ssh_port" "$DEPLOY_USER" "${host_ip:-YOUR_VPS_IP}"

  if [[ ! -s "$auth" && "$NONINTERACTIVE" != 1 ]] && confirm "authorized_keys is empty. Open it now to paste the public key?"; then
    sudo -u "$DEPLOY_USER" "${EDITOR:-nano}" "$auth"
  fi

  printf '\n\033[1;32m=== CI/CD preparation complete ===\033[0m\n'
}

# ----------------------------------------------------------------------------
# 5. Regenerate workflows for tracked sites
# ----------------------------------------------------------------------------
regenerate_workflows() {
  need_root
  if ! compgen -G "${SITES_META_DIR}/*.meta" > /dev/null; then
    warn "No sites tracked in ${SITES_META_DIR}."
    warn "Create a site with option 2 first — its metadata will be saved automatically."
    return
  fi
  local meta
  for meta in "${SITES_META_DIR}"/*.meta; do
    # shellcheck disable=SC1090
    ( set +u; source "$meta"
      generate_workflow_for_site \
        "${DOMAIN:-}" "${TYPE:-}" "${SITE_DIR:-}" "${APP_DIR:-}" \
        "${PUBLIC_DIR:-}" "${BACKEND_DIR:-}" "${PYTHON_DIR:-}" "${SERVICE_NAME:-}"
    )
  done
  say "Workflows regenerated in ${WORKFLOW_DIR}"
  ls -1 "${WORKFLOW_DIR}"/*.yml 2>/dev/null || true
}

# ----------------------------------------------------------------------------
# 6. Web panel installation (port 9001)
# ----------------------------------------------------------------------------
panel_install() {
  need_root
  local src
  src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

  [[ -f "$src/panel/app.py" ]] || die "panel/ directory not found next to ${SCRIPT_NAME}. Clone the full repo first."

  say "Installing VPS Monitor panel"
  install -d -m 755 "$PANEL_DIR/static" "$TOOLING_DIR" "$PANEL_CONF_DIR" "$PANEL_VAR_DIR"
  install -m 644 "$src/panel/app.py" "$PANEL_DIR/app.py"
  install -m 644 "$src/panel/static/"*.html "$src/panel/static/"*.js "$src/panel/static/"*.css "$PANEL_DIR/static/" 2>/dev/null || true
  install -m 755 "$src/${SCRIPT_NAME}" "$TOOLING_DIR/${SCRIPT_NAME}"

  local token_file="${PANEL_CONF_DIR}/token"
  if [[ ! -s "$token_file" ]]; then
    openssl rand -hex 24 > "$token_file"
    chmod 600 "$token_file"
  fi
  touch "${PANEL_CONF_DIR}/github.token"
  chmod 600 "${PANEL_CONF_DIR}/github.token"

  cat > /etc/systemd/system/vps-panel.service <<UNIT
[Unit]
Description=VPS Monitor Panel
After=network.target
[Service]
Type=simple
ExecStart=/usr/bin/python3 ${PANEL_DIR}/app.py
Environment=PANEL_PORT=${PANEL_PORT}
Restart=always
RestartSec=3
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable --now vps-panel.service

  if has ufw && ufw status 2>/dev/null | grep -q "Status: active"; then
    ufw allow "${PANEL_PORT}/tcp" >/dev/null
    say "Firewall rule added for port ${PANEL_PORT}/tcp"
  fi

  local host_ip; host_ip="$(detect_public_ip)"
  printf '\n\033[1;32m=== VPS Monitor panel installed ===\033[0m\n'
  printf '  URL   : http://%s:%s\n' "${host_ip:-YOUR_VPS_IP}" "$PANEL_PORT"
  printf '  Token : %s\n' "$(cat "$token_file")"
  printf '  (token stored in %s — never shown again in full)\n' "$token_file"
  printf '  Service: systemctl {status|restart|stop} vps-panel\n'
}

usage() {
  cat <<'EOF'
Usage: sudo bash vps-site-setup.sh [command]

  (no command)      interactive menu
  setup             base stack (nginx, php, mariadb, postgresql, composer,
                    node, python, certbot) + git setup + deploy key
  panel             install the VPS Monitor web panel on port 9001
  all               setup + panel
  detect [--json]   show installed stack / machine-readable output
  install <tool>    nginx|mariadb|postgresql|php|composer|git|node|python|certbot|all
  site-add <domain>  non-interactive site provisioning. Domain as argument or
                     SITE_DOMAIN env var (required). Other env vars:
                       SITE_TYPE   1-6 or auto (default auto)
                      SITE_REPO_URL, SITE_REPO_PATH
                      SITE_DB     mariadb|postgres|none (default none)
                      SITE_PUBLIC_REL, SITE_APP_DIR, SITE_PORT, SITE_APP_USER,
                      SITE_BACKEND_REL, SITE_DIST_REL, SITE_API_PREFIX,
                      SITE_NPM_SCRIPT, SITE_PYTHON_EXEC, GITHUB_REPO
  deploy <domain>   run the site's deploy steps locally (same as CI workflow)
  cicd              GitHub Actions CI/CD preparation (non-interactive)
  menu              interactive menu
EOF
}

# ----------------------------------------------------------------------------
# 7. Main menu
# ----------------------------------------------------------------------------
main_menu() {
  need_root
  [[ -r /etc/os-release ]] || die "Cannot identify OS."
  # shellcheck disable=SC1091
  . /etc/os-release
  if [[ "${ID:-}" != "ubuntu" ]]; then
    warn "This script targets Ubuntu 24.04. Detected: ${PRETTY_NAME:-unknown}"
    confirm "Continue anyway?" || exit 0
  fi

  while true; do
    printf '\n========================================\n'
    printf ' Native VPS Site Setup (Nginx)\n'
    printf '========================================\n'
    printf '  1) Setup base stack (nginx, PHP-FPM, MariaDB, PostgreSQL, Composer, Node.js, Python, Certbot) + git\n'
    printf '  2) Add a domain/subdomain site\n'
    printf '       1) PHP/Laravel only         2) Node.js standalone\n'
    printf '       3) Static frontend only     4) Vite + Node.js backend\n'
    printf '       5) Laravel + Python service 6) Python standalone\n'
    printf '  3) List enabled Nginx sites\n'
    printf '  4) Prepare for GitHub Actions CI/CD (deploy user + sudoers + workflows)\n'
    printf '  5) Regenerate GitHub Actions workflows for tracked sites\n'
    printf '  6) Install / reinstall VPS Monitor web panel (port %s)\n' "$PANEL_PORT"
    printf '  7) Exit\n'
    read -r -p "Choose [1-7]: " choice
    case "$choice" in
      1) install_base_stack ;;
      2) add_site ;;
      3) list_sites ;;
      4) prepare_cicd ;;
      5) regenerate_workflows ;;
      6) panel_install ;;
      7) exit 0 ;;
      *) warn "Choose 1-7." ;;
    esac
  done
}

main() {
  local cmd="${1:-}"
  [[ $# -gt 0 ]] && shift

  case "$cmd" in
    ""|menu) main_menu "$@" ;;
    setup)   NONINTERACTIVE=1; need_root; install_base_stack ;;
    panel)   NONINTERACTIVE=1; need_root; panel_install ;;
    all)     NONINTERACTIVE=1; need_root; install_base_stack; panel_install ;;
    detect)  detect_stack "${1:-}" ;;
    install) NONINTERACTIVE=1; need_root; install_tool "${1:-}" ;;
    site-add) NONINTERACTIVE=1; need_root; add_site "${1:-}" ;;
    deploy)  NONINTERACTIVE=1; deploy_local_site "${1:-}" ;;
    cicd)    NONINTERACTIVE=1; need_root; prepare_cicd ;;
    help|-h|--help) usage ;;
    *) usage; die "Unknown command '${cmd}'." ;;
  esac
}

main "$@"
