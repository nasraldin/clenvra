# Offline regression checks for the workflow that builds pull request code.
require "yaml"
workflow = YAML.safe_load(File.read(File.expand_path("../.github/workflows/ci.yml", __dir__)))
job = workflow.fetch("jobs").fetch("check")
steps = job.fetch("steps")
errors = []
errors << "Require read-only repository access" unless workflow["permissions"] == {"contents" => "read"}
errors << "Do not override workflow permissions" if job.key?("permissions")
errors << "Use native steps without external action dependencies" if steps.any? { |s| s.key?("uses") }
tokens = steps.select { |s| s.to_s.match?(/github\.token|GITHUB_TOKEN|CI_READ_TOKEN/) }
fetch = steps.find { |s| s["id"] == "source" }
unless fetch && tokens == [fetch] && fetch["run"].include?("credential.helper=") &&
    fetch["run"].include?("rev-parse HEAD") && fetch["run"].include?('$GITHUB_SHA') &&
    !fetch["run"].include?("git config")
  errors << "Scope authentication to source retrieval and verify the checked out SHA"
end
if steps.any? { |step| step["run"].to_s.match?(/\bsudo\b|xcode-select\s+(-s|--switch)/) }
  errors << "Use job-local Xcode selection without sudo"
end
errors << "Retain test summaries" unless steps.any? { |s| s["if"] == "always()" && s["run"].include?("xcresulttool") }
abort errors.join("\n") unless errors.empty?
puts "CI permission, dependencies, checkout, summary and toolchain policy passed"
