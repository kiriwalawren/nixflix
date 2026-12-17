{ pkgs, ... }:
let
  printError = import ../../modules/prowlarr/printError.nix { inherit pkgs; };
in
{
  prowlarr-print-error-hides-secrets =
    pkgs.runCommand "unit-test-prowlarr-print-error-hides-secrets" { }
      ''
        cat > unavailable.json <<'JSON'
        {
          "message": "HTTP request failed: [503:ServiceUnavailable] [GET] at [https://indexer.example/api?t=caps&apikey=SECRET]",
          "description": "HttpException: [GET] at [https://indexer.example/api?t=caps&apikey=SECRET]"
        }
        JSON
        echo '[{"propertyName": "ApiKey", "errorMessage": "Invalid API key at http://me:SECRET@app.example:80/SECRET/rss", "attemptedValue": "SECRET"}]' > invalid.json
        echo '<html>SECRET</html>' > page.html

        for file in unavailable.json invalid.json page.html; do
          ${printError} "$file" | tee -a output
        done
        if grep SECRET output; then
          echo "FAIL: a secret was printed"
          exit 1
        fi
        grep -Fx 'HTTP request failed: [503:ServiceUnavailable] [GET] at [https://indexer.example/...]' output
        grep -Fx 'Invalid API key at http://app.example:80/...' output
        grep -Fx 'Prowlarr did not return a readable error' output
        echo 'PASS: prowlarr-print-error-hides-secrets' > $out
      '';
}
