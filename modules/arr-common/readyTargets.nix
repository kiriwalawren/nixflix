serviceName:
import ../../lib/readyTargets.nix {
  app = serviceName;
  setupRestartsApp = true;
}
