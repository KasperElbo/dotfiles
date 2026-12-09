#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/test.sh
source "$repo_root/tests/lib/test.sh"

test_install_cleanup_trap
test_new_root
test_root="$TEST_ROOT"

mock_bin="$test_root/bin"
command_log="$test_root/commands.log"
mkdir -p "$test_root/xdg" "$test_root/data/applications"

# Fixture .desktop files: set_default_mime_type only claims a mimetype when a
# matching desktop entry actually exists, so create the ones this profile uses.
for desktop_entry in \
  org.kde.gwenview.desktop org.kde.okular.desktop org.kde.ark.desktop \
  mpv.desktop; do
  : >"$test_root/data/applications/$desktop_entry"
done

# The in-place edits below pass -i an attached suffix, the one spelling GNU and
# BSD sed both read as a backup suffix rather than as the script.
mime_store="$test_root/mimeapps.store"
: >"$mime_store"

test_stub_init "$test_root"
test_stub_install "$test_root" dnf
test_stub_install "$test_root" sudo
test_stub_allow "$test_root" dnf install -y ark gwenview okular
test_stub_allow "$test_root" dnf install -y gimp pdfarranger skanpage chromium xdg-utils desktop-file-utils
test_stub_allow "$test_root" dnf install -y distribution-gpg-keys
test_stub_allow "$test_root" dnf install -y --setopt=localpkg_gpgcheck=1 \
  https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-90.noarch.rpm \
  https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-90.noarch.rpm
test_stub_allow "$test_root" dnf install -y mpv
test_stub_allow "$test_root" sudo dnf install -y ark gwenview okular
test_stub_allow "$test_root" sudo dnf install -y gimp pdfarranger skanpage chromium xdg-utils desktop-file-utils
test_stub_allow "$test_root" sudo dnf install -y distribution-gpg-keys
test_stub_allow "$test_root" sudo dnf install -y --setopt=localpkg_gpgcheck=1 \
  https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-90.noarch.rpm \
  https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-90.noarch.rpm
test_stub_allow "$test_root" sudo dnf install -y mpv

cat >"$test_root/handlers/dnf" <<'EOF'
#!/usr/bin/env bash
printf 'dnf %s\n' "$*" >>"$COMMAND_LOG"
EOF

# `rpm -E %fedora` answers here, instead of printing nothing and leaving
# the release out of the URLs this suite then asserted. The installer
# refuses an unreadable release now, so a fixture that kept modelling the
# old behaviour would assert the refusal rather than the bootstrap.
# `--import` is logged, so the order of import and install is observable.
cat >"$mock_bin/rpm" <<EOF
#!/usr/bin/env bash
case "\$1" in
-q)
  for present in \$RPM_PRESENT; do
    [[ "\$2" == "\$present" ]] && exit 0
  done
  exit 1
  ;;
-E)
  [[ "\$2" == '%fedora' ]] || exit 1
  printf '%s\\n' "\$MOCK_FEDORA_RELEASE"
  ;;
--import) printf 'rpm %s\\n' "\$*" >>"\$COMMAND_LOG" ;;
esac
exit 0
EOF

cat >"$test_root/handlers/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"$COMMAND_LOG"
exec "$@"
EOF

cat >"$mock_bin/xdg-mime" <<'EOF'
#!/usr/bin/env bash
store="$XDG_MIME_STORE"
case "$1" in
query)
  mime="$3"
  awk -F= -v m="$mime" '$1 == m { print substr($0, length(m) + 2) }' "$store"
  ;;
default)
  desktop="$2"
  shift 2
  for mime in "$@"; do
    if grep -q "^$mime=" "$store" 2>/dev/null; then
      sed -i.bak "s#^$mime=.*#$mime=$desktop#" "$store" && rm -f "$store.bak"
    else
      printf '%s=%s\n' "$mime" "$desktop" >>"$store"
    fi
  done
  ;;
esac
EOF

cat >"$mock_bin/update-desktop-database" <<'EOF'
#!/usr/bin/env bash
printf 'update-desktop-database %s\n' "$*" >>"$COMMAND_LOG"
EOF

chmod +x "$mock_bin"/* "$test_root/handlers"/*

printf 'ID=fedora\n' >"$test_root/os-release"

# The RPM Fusion signing keys distribution-gpg-keys installs, as a fixture:
# the bootstrap imports these before it installs the release packages, and
# refuses outright when they are absent.
rpm_fusion_keys="$test_root/distribution-gpg-keys"
mkdir -p "$rpm_fusion_keys"
for rpm_fusion_variant in free nonfree; do
  printf 'key\n' \
    >"$rpm_fusion_keys/RPM-GPG-KEY-rpmfusion-$rpm_fusion_variant-fedora-90"
  test_stub_allow "$test_root" sudo rpm --import \
    "$rpm_fusion_keys/RPM-GPG-KEY-rpmfusion-$rpm_fusion_variant-fedora-90"
done

test_environment=(
  env
  "HOME=$test_root/home"
  "XDG_CONFIG_HOME=$test_root/xdg"
  "XDG_DATA_HOME=$test_root/data"
  "PATH=$mock_bin:$PATH"
  "COMMAND_LOG=$command_log"
  "OS_RELEASE_FILE=$test_root/os-release"
  "XDG_MIME_STORE=$mime_store"
  "MOCK_FEDORA_RELEASE=90"
  "RPM_FUSION_KEY_DIR=$rpm_fusion_keys"
)

run_install() {
  RPM_PRESENT="${RPM_PRESENT:-}" "${test_environment[@]}" \
    "$repo_root/platforms/fedora/scripts/install-desktop-tools.sh" "$@" >/dev/null
}

# --- dry-run makes no changes and reports missing baseline packages -------

dry_run_output="$(RPM_PRESENT="" "${test_environment[@]}" \
  "$repo_root/platforms/fedora/scripts/install-desktop-tools.sh" --dry-run)"
grep -Fq 'Currently missing and would be installed: ark gwenview okular' \
  <<<"$dry_run_output"
grep -Fq 'Force-override existing default applications: false' <<<"$dry_run_output"
grep -Fq 'Web mail:  Outlook Web App in a standalone Chromium window' \
  <<<"$dry_run_output"
grep -Fq 'No changes were made.' <<<"$dry_run_output"

force_dry_run_output="$(RPM_PRESENT="" "${test_environment[@]}" \
  "$repo_root/platforms/fedora/scripts/install-desktop-tools.sh" --dry-run --force-defaults)"
grep -Fq 'Force-override existing default applications: true' \
  <<<"$force_dry_run_output"
grep -Fq 'overriding any existing default' <<<"$force_dry_run_output"

if [[ -s "$command_log" ]]; then
  printf 'Dry-run executed a mutating command.\n' >&2
  exit 1
fi
if [[ -s "$mime_store" ]]; then
  printf 'Dry-run changed MIME associations.\n' >&2
  exit 1
fi
if [[ -e "$test_root/data/applications/outlook-owa.desktop" ]]; then
  printf 'Dry-run installed the Outlook Web desktop entry.\n' >&2
  exit 1
fi

# --- missing baseline apps are installed, never assumed present -----------

RPM_PRESENT="" run_install
grep -Fq 'sudo dnf install -y ark gwenview okular' "$command_log"
grep -Fq 'sudo dnf install -y gimp pdfarranger skanpage chromium xdg-utils desktop-file-utils' \
  "$command_log"
grep -Fq 'sudo dnf install -y mpv' "$command_log"
printf 'PASS: missing Fedora KDE baseline apps are installed\n'

# --- the Outlook Web desktop entry is the tracked asset, indexed -----------

[[ "$(<"$test_root/data/applications/outlook-owa.desktop")" == \
  "$(<"$repo_root/platforms/fedora/assets/outlook-owa.desktop")" ]]
grep -Fqx "update-desktop-database $test_root/data/applications" "$command_log"
grep -Fqx 'web_mail=outlook-owa' "$test_root/xdg/dotfiles/desktop-tools.conf"
printf 'PASS: the Outlook Web desktop entry is installed from the tracked asset\n'

# --- an already-present baseline is reused, not reinstalled ----------------

: >"$command_log"
: >"$mime_store"
RPM_PRESENT="ark gwenview okular" run_install
if grep -E '^sudo dnf install -y ark gwenview okular' "$command_log"; then
  printf 'Desktop-tools profile reinstalled an already-present KDE baseline app.\n' >&2
  exit 1
fi
grep -Fq 'sudo dnf install -y gimp pdfarranger skanpage chromium xdg-utils desktop-file-utils' \
  "$command_log"
printf 'PASS: an existing Fedora KDE baseline is reused, not duplicated\n'

# --- default applications are set for images, PDFs, archives and media -----

grep -Fqx 'image/jpeg=org.kde.gwenview.desktop' "$mime_store"
grep -Fqx 'application/pdf=org.kde.okular.desktop' "$mime_store"
grep -Fqx 'application/zip=org.kde.ark.desktop' "$mime_store"
grep -Fqx 'video/mp4=mpv.desktop' "$mime_store"
printf 'PASS: sensible default applications are set for each category\n'

# --- rerunning is idempotent and does not touch an existing user choice ----

state_file="$test_root/xdg/dotfiles/desktop-tools.conf"
first_state="$(sha256sum "$state_file")"

sed -i.bak 's#^image/jpeg=.*#image/jpeg=some-other-viewer.desktop#' "$mime_store"
rm -f "$mime_store.bak"

RPM_PRESENT="ark gwenview okular" run_install
second_state="$(sha256sum "$state_file")"

[[ "$first_state" == "$second_state" ]]
grep -Fqx 'image/jpeg=some-other-viewer.desktop' "$mime_store"
grep -Fqx 'application/pdf=org.kde.okular.desktop' "$mime_store"
printf 'PASS: rerunning is idempotent and keeps an existing user MIME choice\n'

# --- --force-defaults overrides an existing choice on request ---------------

RPM_PRESENT="ark gwenview okular" run_install --force-defaults
grep -Fqx 'image/jpeg=org.kde.gwenview.desktop' "$mime_store"
grep -Fqx 'application/pdf=org.kde.okular.desktop' "$mime_store"
grep -Fqx 'force_defaults=true' "$state_file"
printf 'PASS: --force-defaults overrides an existing default application\n'

# --- RPM Fusion is enabled before mpv is installed --------------------------

if grep -Fq 'terra' "$command_log"; then
  printf 'Desktop-tools profile must not depend on the Terra repository.\n' >&2
  exit 1
fi
grep -Fq 'rpmfusion' "$command_log"
printf 'PASS: RPM Fusion is enabled for full multimedia codec support\n'

# --- and enabled against keys Fedora signed, not against nothing -----------

# The two release packages are what install the keys every later RPM Fusion
# package is checked against, so until they are installed there is nothing
# on the machine to check them against: dnf's localpkg_gpgcheck is off by
# default and Fedora's keyring carries no RPM Fusion key.
grep -Fq 'rpm --import' "$command_log"
grep -Fq -- '--setopt=localpkg_gpgcheck=1' "$command_log"
first_rpm_fusion_command="$(grep -nE 'rpm --import|rpmfusion-free-release' \
  "$command_log" | head -n1)"
if [[ "$first_rpm_fusion_command" != *'rpm --import'* ]]; then
  printf 'The RPM Fusion release packages were installed before the keys.\n' >&2
  exit 1
fi
printf 'PASS: the RPM Fusion keys are imported before the release packages\n'

# --- the verifier reports through the shared verification contract ---------

# The verifier gets only these commands and the few tools the scripts need, so
# a desktop application installed on the machine running the suite can never
# stand in for a missing one.
verify_bin="$test_root/verify-bin"
mkdir -p "$verify_bin"
for command_name in ark gwenview okular gimp pdfarranger mpv skanpage \
  chromium-browser outlook-web; do
  ln -s /usr/bin/true "$verify_bin/$command_name"
done
# desktop-file-validate stands in for the real checker: an entry is invalid
# exactly when a test has marked it so.
cat >"$verify_bin/desktop-file-validate" <<'EOF'
#!/usr/bin/env bash
! grep -Fq 'invalid' "$1"
EOF
chmod +x "$verify_bin/desktop-file-validate"
for command_name in awk bash dirname env grep sed; do
  ln -s "$(command -v "$command_name")" "$verify_bin/$command_name"
done
run_verifier() {
  run_capture "${test_environment[@]}" "PATH=$verify_bin:$mock_bin" \
    "$repo_root/platforms/fedora/scripts/verify-desktop-tools.sh"
}

run_verifier
assert_success
assert_contains "$TEST_OUTPUT" 'Desktop-tools verification passed.'

sed -i.bak 's#^image/jpeg=.*#image/jpeg=some-other-viewer.desktop#' "$mime_store"
rm -f "$mime_store.bak"
run_verifier
assert_success
assert_contains "$TEST_OUTPUT" 'image/jpeg default is some-other-viewer.desktop'
assert_contains "$TEST_OUTPUT" 'Desktop-tools verification passed with warnings:'
assert_contains "$TEST_OUTPUT" ' 1 warning(s)'

rm -f "$verify_bin/gimp"
run_verifier
assert_failure
assert_contains "$TEST_OUTPUT" 'gimp not found'
assert_contains "$TEST_OUTPUT" 'Desktop-tools verification failed:'
assert_contains "$TEST_OUTPUT" ' 1 failure(s), 1 warning(s)'
printf 'PASS: the desktop-tools verifier counts failures and warnings through the shared library\n'

ln -s /usr/bin/true "$verify_bin/gimp"
web_mail_entry="$test_root/data/applications/outlook-owa.desktop"
run_verifier
assert_success
assert_contains "$TEST_OUTPUT" 'Outlook Web desktop entry installed and valid'

printf 'Name=Outlook (example tenant)\n' >>"$web_mail_entry"
run_verifier
assert_success
assert_contains "$TEST_OUTPUT" 'Outlook Web desktop entry differs from the tracked asset'

printf 'invalid\n' >>"$web_mail_entry"
run_verifier
assert_failure
assert_contains "$TEST_OUTPUT" 'Outlook Web desktop entry fails desktop-file-validate'

rm -f "$web_mail_entry"
run_verifier
assert_failure
assert_contains "$TEST_OUTPUT" "Outlook Web desktop entry missing: $web_mail_entry"
printf 'PASS: the verifier requires a valid Outlook Web desktop entry\n'

# --- the launcher surfaces a missing Chromium instead of doing nothing ------

launcher_bin="$test_root/launcher-bin"
mkdir -p "$launcher_bin"
ln -s "$(command -v bash)" "$launcher_bin/bash"
ln -s "$(command -v env)" "$launcher_bin/env"
cat >"$launcher_bin/notify-send" <<'EOF'
#!/usr/bin/env bash
printf 'notify-send %s\n' "$*" >>"$COMMAND_LOG"
EOF
chmod +x "$launcher_bin/notify-send"
: >"$command_log"

run_capture env "PATH=$launcher_bin" "COMMAND_LOG=$command_log" \
  "$repo_root/bin/.local/bin/outlook-web"
assert_failure
assert_contains "$TEST_OUTPUT" 'chromium-browser not found'
grep -Fq 'notify-send Outlook Web chromium-browser not found' "$command_log"

cat >"$launcher_bin/chromium-browser" <<'EOF'
#!/usr/bin/env bash
printf 'chromium-browser %s\n' "$*" >>"$COMMAND_LOG"
EOF
chmod +x "$launcher_bin/chromium-browser"
: >"$command_log"
run_capture env "PATH=$launcher_bin" "COMMAND_LOG=$command_log" \
  "$repo_root/bin/.local/bin/outlook-web"
assert_success
grep -Fqx 'chromium-browser --app=https://outlook.office.com/mail/' "$command_log"
printf 'PASS: outlook-web opens the app window, or reports a missing Chromium\n'

printf 'Desktop-tools package, MIME-association, and idempotency tests passed.\n'
