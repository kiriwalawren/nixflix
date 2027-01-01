# Bazarr validates its settings at startup and resets each one that fails to
# its default, logging only an error (bazarr/app/config.py). It also ignores
# settings it does not have. A bad value or a misspelled key from Nix would
# therefore be silently ignored on every start.
#
# This runs Bazarr's own validators against an empty config dir, so the only
# non-default values are the DYNACONF_* env vars nixflix sets, and reports
# every one they reject and every one that no validator covers.
# Usage: check-settings.py <bazarr lib dir>
import os
import sys
import tempfile

bazarr = sys.argv[1]
config_dir = tempfile.TemporaryDirectory()
sys.argv = ["bazarr", "--config", config_dir.name]
sys.path[:0] = [f"{bazarr}/bazarr", f"{bazarr}/libs", f"{bazarr}/custom_libs", bazarr]

from dynaconf.validator import ValidationError, ValidatorList  # noqa: E402

validate_all = ValidatorList.validate_all


def unknown_settings(validators):
    """The settings in DYNACONF_* env vars that Bazarr has no validator for."""
    known = {name.lower() for validator in validators for name in validator.names}
    for name in sorted(os.environ):
        if name.startswith("DYNACONF_"):
            setting = name.removeprefix("DYNACONF_").replace("__", ".").lower()
            if setting not in known:
                yield setting


def check(self, *args, **kwargs):
    # Bazarr's config module calls this once on import with all of its
    # validators. Run it, report every failure, and exit before Bazarr's
    # reset loop or the rest of its startup runs.
    status = 0
    for setting in unknown_settings(self):
        print(f"nixflix: Bazarr has no setting {setting}", file=sys.stderr)
        status = 1
    try:
        validate_all(self, *args, **kwargs)
    except ValidationError as e:
        for validator, message in e.details:
            print(
                f"nixflix: Bazarr rejected {validator.names[0]}: {message}",
                file=sys.stderr,
            )
        status = 1
    sys.stderr.flush()
    config_dir.cleanup()
    os._exit(status)


ValidatorList.validate_all = check

import app.config  # noqa: E402,F401

sys.exit("nixflix: Bazarr's config module never ran its validators")
