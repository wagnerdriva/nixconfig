{ claude-code }:

# Track the official native release independently of the pinned NixOS channel,
# while keeping Nixpkgs' runtime dependencies, sandbox helpers and version check.
# Checksums: https://downloads.claude.ai/claude-code-releases/2.1.340/manifest.json
claude-code.override {
  manifest = {
    version = "2.1.340";
    platforms = {
      linux-x64.checksum = "cbb5466c580f0d0dbff671571eba215867736d43af8e7b894446fd4393aac5b4";
      linux-arm64.checksum = "1b4d58966e975d11ad2c7d93ff9bb534d827ebe6ea0e14567089e45804a8fb2a";
      darwin-x64.checksum = "1f8059727bce5863fa1d7119081cb21389cf46890afbb22b33080a97926c03ce";
      darwin-arm64.checksum = "20acc3551e32efebaca0a3baba9902a3215545fe0b50fa692de593b3fb31b91f";
    };
  };
}
