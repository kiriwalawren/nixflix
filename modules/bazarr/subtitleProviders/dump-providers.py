# Prints Bazarr's subtitle providers as JSON: each provider in subliminal's
# registry, with the type, default and choices of each setting in its section,
# from the validators that Bazarr's config module registers on import. Runs
# offline, with Bazarr's own Python. Usage: dump-providers.py <bazarr lib dir>
import json
import os
import sys
import tempfile

bazarr = sys.argv[1]
config_dir = tempfile.TemporaryDirectory()
sys.argv = ["bazarr", "--config", config_dir.name]
sys.path[:0] = [f"{bazarr}/bazarr", f"{bazarr}/libs", f"{bazarr}/custom_libs", bazarr]
# Read on import by Bazarr's modules; bazarr.py sets them otherwise
os.environ.setdefault("SZ_USER_AGENT", "nixflix")
os.environ.setdefault("BAZARR_VERSION", "nixflix")

# Dynaconf comes from Bazarr's libs folder, so this import must follow the
# sys.path change above. It is also the copy that Bazarr's config module
# imports, which is why patching it below captures Bazarr's validators
from dynaconf.validator import ValidatorList  # noqa: E402

TYPES = {bool: "bool", int: "int", float: "float", str: "str", list: "list"}
validators = []
validate_all = ValidatorList.validate_all


def capture(self, *args, **kwargs):
    # Bazarr's config module calls this once on import with all of its validators
    validators.extend(self)
    return validate_all(self, *args, **kwargs)


ValidatorList.validate_all = capture

# importing app.config must come after the patch, because it registers
# its validators as soon as it is imported
import app.config  # noqa: E402,F401
from subliminal_patch.extensions import provider_registry  # noqa: E402
from subtitles.refiners.anidb import providers_requiring_anidb_api  # noqa: E402


def setting(validator):
    kind = validator.operations.get("is_type_of")
    kinds = kind if isinstance(kind, tuple) else (kind,)
    return {
        "default": validator.default,
        "types": [TYPES[kind] for kind in kinds if kind in TYPES],
        "choices": list(validator.operations.get("is_in") or []) or None,
    }


providers = {
    name: {"needsAnidb": name in providers_requiring_anidb_api, "settings": {}}
    for name in provider_registry.names()
}
for validator in validators:
    for name in validator.names:
        section, _, key = name.partition(".")
        if section in providers and key and "." not in key:
            providers[section]["settings"][key] = setting(validator)

print(json.dumps(providers, sort_keys=True, default=repr))
