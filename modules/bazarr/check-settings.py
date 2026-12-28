# Bazarr validates its settings at startup and resets each one that fails to
# its default, logging only an error (bazarr/app/config.py). A bad value from
# Nix would therefore be silently ignored on every start.
#
# This runs Bazarr's own validators against an empty config dir, so the only
# non-default values are the DYNACONF_* env vars nixflix sets, and reports
# every one they reject. Usage: check-settings.py <bazarr lib dir>
import os
import sys
import tempfile

bazarr = sys.argv[1]
config_dir = tempfile.TemporaryDirectory()
sys.argv = ["bazarr", "--config", config_dir.name]
sys.path[:0] = [f"{bazarr}/bazarr", f"{bazarr}/libs", f"{bazarr}/custom_libs", bazarr]

from dynaconf.validator import ValidationError, ValidatorList  # noqa: E402

validate_all = ValidatorList.validate_all


def check(self, *args, **kwargs):
    # Bazarr's config module calls this once on import with all of its
    # validators. Run it, report every failure, and exit before Bazarr's
    # reset loop or the rest of its startup runs.
    try:
        validate_all(self, *args, **kwargs)
    except ValidationError as e:
        for validator, message in e.details:
            print(
                f"nixflix: Bazarr rejected {validator.names[0]}: {message}",
                file=sys.stderr,
            )
        status = 1
    else:
        status = 0
    sys.stderr.flush()
    config_dir.cleanup()
    os._exit(status)


ValidatorList.validate_all = check

import app.config  # noqa: E402,F401

sys.exit("nixflix: Bazarr's config module never ran its validators")
