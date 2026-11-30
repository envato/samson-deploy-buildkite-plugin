#!/usr/bin/env bats

load "${BATS_PLUGIN_PATH}/load.bash"

# Uncomment to enable stub debugging
# export CURL_STUB_DEBUG=/dev/tty

setup() {
  export BUILDKITE_COMMIT="abc123"
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL="https://example.com"
  export BUILDKITE_BUILD_ID="1"
  export BUILDKITE_BUILD_NUMBER="1"
  export BUILDKITE_BUILD_URL="example.com"
  export BUILDKITE_MESSAGE="message"
  export BUILDKITE_BRANCH="branch"
  export BUILDKITE_SOURCE="source"
  rm -rf /tmp/foo /tmp/curl_config /tmp/curl_args
  stub mktemp "-d : mkdir -p /tmp/foo ; echo /tmp/foo"
}

save_curl_config_and_args='cat > /tmp/curl_config ; printf "%s\\n" "$@" > /tmp/curl_args'

assert_sent_to() {
  assert_equal "$(cat /tmp/curl_config)" "url = \"$1\""
}

@test "curl succeeds" {

  stub curl "::$save_curl_config_and_args ; echo 201 ; echo 'curl_output' > /tmp/foo/samson_output"

  run $PWD/hooks/command

  assert_output --partial "--- Sending Samson webhook"
  assert_output --partial "HTTP code: 201"
  refute_output --partial "curl_output"
  assert_success
  assert_output --partial "url is deprecated"
  assert_sent_to "https://example.com"
  unstub curl
}

@test "curl fails 4xx" {
  expected_payload='{\n "event": "build.finished",\n  "build": {\n    "id": "1",\n    "url": "UNIMPLEMENTED",\n    "web_url": "example.com",\n    "number": 1,\n    "state": "passed",\n    "blocked": false,\n    "message": "message",\n    "commit": "abc123",\n    "branch": "branch",\n    "tag": null,\n    "source": "source",\n    "creator": null,\n    "created_at": "1970-01-01 00:00:00 UTC",\n    "scheduled_at": "1970-01-01 00:00:00 UTC",\n    "started_at": "1970-01-01 00:00:00 UTC",\n    "finished_at": "1970-01-01 00:00:00 UTC",\n    "meta_data": {},\n    "pull_request": null\n  },\n  "pipeline": {},\n  "sender": null\n}'

  stub curl "::echo 400 ; echo 'curl_output' > /tmp/foo/samson_output"

  run $PWD/hooks/command

  assert_output --partial "--- Sending Samson webhook"
  assert_output --partial "HTTP code: 400"
  assert_output --partial "curl_output"
  assert_failure 1
  unstub curl
}

@test "curl fails 5xx" {
  expected_payload='{\n "event": "build.finished",\n  "build": {\n    "id": "1",\n    "url": "UNIMPLEMENTED",\n    "web_url": "example.com",\n    "number": 1,\n    "state": "passed",\n    "blocked": false,\n    "message": "message",\n    "commit": "abc123",\n    "branch": "branch",\n    "tag": null,\n    "source": "source",\n    "creator": null,\n    "created_at": "1970-01-01 00:00:00 UTC",\n    "scheduled_at": "1970-01-01 00:00:00 UTC",\n    "started_at": "1970-01-01 00:00:00 UTC",\n    "finished_at": "1970-01-01 00:00:00 UTC",\n    "meta_data": {},\n    "pull_request": null\n  },\n  "pipeline": {},\n  "sender": null\n}'

  stub curl "::echo 500 ; echo 'curl_output' > /tmp/foo/samson_output"

  run $PWD/hooks/command

  assert_output --partial "--- Sending Samson webhook"
  assert_output --partial "HTTP code: 500"
  assert_output --partial "curl_output"
  assert_failure 2
  unstub curl
}

@test "builds the URL from base_url and SAMSON_WEBHOOK_TOKEN" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com/"
  export SAMSON_WEBHOOK_TOKEN="0123456789abcdef0123456789abcdef"

  stub curl "::$save_curl_config_and_args ; echo 201"

  run $PWD/hooks/command

  assert_success
  assert_output --partial "HTTP code: 201"
  assert_sent_to "https://samson.example.com/integrations/buildkite/0123456789abcdef0123456789abcdef"
  unstub curl
}

@test "reads the token from the variable named by token_env" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_TOKEN_ENV="SAMSON_API_WEBHOOK_TOKEN"
  export SAMSON_API_WEBHOOK_TOKEN="fedcba9876543210fedcba9876543210"

  stub curl "::$save_curl_config_and_args ; echo 201"

  run $PWD/hooks/command

  assert_success
  assert_output --partial "Sending to https://samson.example.com with the token from SAMSON_API_WEBHOOK_TOKEN"
  assert_sent_to "https://samson.example.com/integrations/buildkite/fedcba9876543210fedcba9876543210"
  unstub curl
}

@test "fails when the token variable is not set" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  unset SAMSON_WEBHOOK_TOKEN
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "SAMSON_WEBHOOK_TOKEN environment variable is empty or not set"
}

@test "fails when token_env is not a valid variable name" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_TOKEN_ENV='x[$(id)]'

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "token_env is not a valid environment variable name"
}

@test "fails when neither url nor base_url is set" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "Set base_url"
}

@test "fails when both url and base_url are set" {
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "Set either url or base_url, not both"
}

@test "fails when curl cannot send the request" {
  stub curl "::exit 6"

  run $PWD/hooks/command

  assert_failure 3
  assert_output --partial "Could not send the webhook to Samson"
  unstub curl
}

@test "fails when token_env is set together with url" {
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_TOKEN_ENV="SAMSON_API_WEBHOOK_TOKEN"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "token_env only applies with base_url"
}

@test "fails when base_url is not https:// and a host name" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export SAMSON_WEBHOOK_TOKEN="0123456789abcdef0123456789abcdef"

  for base_url in "samson.example.com" "http://samson.example.com" "https://" \
    "https://samson.example.com/integrations/buildkite/fedcba9876543210fedcba9876543210" ; do
    export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="$base_url"

    run $PWD/hooks/command

    assert_failure 1
    assert_output --partial "base_url must be https:// and a host name"
    refute_output --partial "fedcba9876543210fedcba9876543210"
  done
}

@test "accepts a base_url with a port" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com:8443"
  export SAMSON_WEBHOOK_TOKEN="0123456789abcdef0123456789abcdef"

  stub curl "::$save_curl_config_and_args ; echo 201"

  run $PWD/hooks/command

  assert_success
  assert_sent_to "https://samson.example.com:8443/integrations/buildkite/0123456789abcdef0123456789abcdef"
  unstub curl
}

@test "fails when the token is not 32 lowercase hex characters" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"

  for token in "0123456789abcdef0123456789abcde" "0123456789ABCDEF0123456789ABCDEF" "0123456789abcdef0123456789abcdef " ; do
    export SAMSON_WEBHOOK_TOKEN="$token"

    run $PWD/hooks/command

    assert_failure 1
    assert_output --partial "SAMSON_WEBHOOK_TOKEN environment variable must hold a 32-character lowercase hex token"
  done
}

@test "fails without printing it when token_env holds a token" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL

  for base_url in "https://samson.example.com" "" ; do
    export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="$base_url"

    for token in "0123456789abcdef0123456789abcdef" "abcdef0123456789abcdef0123456789" ; do
      export BUILDKITE_PLUGIN_SAMSON_DEPLOY_TOKEN_ENV="$token"

      run $PWD/hooks/command

      assert_failure 1
      assert_output --partial "token_env must name an environment variable, not hold the token"
      refute_output --partial "$token"
    done
  done
}

@test "reads the token from the environment, not from the hook's own variables" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_TOKEN_ENV="base_url"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "The environment variable named by token_env is empty or not set"
}

@test "trims a trailing newline from the token" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"
  export SAMSON_WEBHOOK_TOKEN=$'0123456789abcdef0123456789abcdef\n'

  stub curl "::$save_curl_config_and_args ; echo 201"

  run $PWD/hooks/command

  assert_success
  assert_sent_to "https://samson.example.com/integrations/buildkite/0123456789abcdef0123456789abcdef"
  unstub curl
}

@test "passes curl the flags that keep the request to HTTPS and the token out of its arguments" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"
  export SAMSON_WEBHOOK_TOKEN="0123456789abcdef0123456789abcdef"

  stub curl "::$save_curl_config_and_args ; echo 201"

  run $PWD/hooks/command

  assert_success
  assert_equal "$(head -n 1 /tmp/curl_args)" "--disable"
  assert_equal "$(grep -A 1 -x -- --proto /tmp/curl_args | tail -n 1)" "=https"
  assert_equal "$(grep -A 1 -x -- --config /tmp/curl_args | tail -n 1)" "-"
  run grep -c 0123456789abcdef0123456789abcdef /tmp/curl_args
  assert_output "0"
  unstub curl
}

@test "never prints the token, whatever Samson or curl does" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"
  export SAMSON_WEBHOOK_TOKEN="0123456789abcdef0123456789abcdef"

  for response in "echo 201" "echo 400" "echo 500" "exit 6" ; do
    stub curl "::cat > /dev/null ; echo error > /tmp/foo/samson_output ; $response"

    run $PWD/hooks/command

    refute_output --partial "0123456789abcdef0123456789abcdef"
    unstub curl
    unstub mktemp
    stub mktemp "-d : mkdir -p /tmp/foo ; echo /tmp/foo"
  done
}

@test "fails when url is not https://" {
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL="http://samson.example.com/integrations/buildkite/fedcba9876543210fedcba9876543210"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "url must start with https:// and contain no spaces"
  refute_output --partial "fedcba9876543210fedcba9876543210"
}

@test "never prints the value of token_env" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"

  for token_env in "abcdef0123456789abcdef012345678" "ABCDEF0123456789ABCDEF0123456789" "abcdef0123456789abcdef01234567890" ; do
    export BUILDKITE_PLUGIN_SAMSON_DEPLOY_TOKEN_ENV="$token_env"

    run $PWD/hooks/command

    assert_failure 1
    refute_output --partial "$token_env"
  done
}

@test "fails when url contains a space" {
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL="https://samson.example.com/integrations/buildkite/fedcba98 76543210fedcba9876543210"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "url must start with https:// and contain no spaces"
}

@test "escapes quotes and backslashes in the url it passes to curl" {
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL='https://samson.example.com/a"b\c'

  stub curl "::$save_curl_config_and_args ; echo 201"

  run $PWD/hooks/command

  assert_success
  assert_equal "$(cat /tmp/curl_config)" 'url = "https://samson.example.com/a\"b\\c"'
  unstub curl
}

@test "fails with exit 3 on an unexpected HTTP code" {
  stub curl "::cat > /dev/null ; echo 302"

  run $PWD/hooks/command

  assert_failure 3
  assert_output --partial "HTTP code: 302"
  unstub curl
}

@test "hides the token when Samson's response repeats it" {
  unset BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_BASE_URL="https://samson.example.com"
  export SAMSON_WEBHOOK_TOKEN="0123456789abcdef0123456789abcdef"

  stub curl "::cat > /dev/null ; echo 'Not found: /integrations/buildkite/0123456789abcdef0123456789abcdef' > /tmp/foo/samson_output ; echo 404"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "Not found: /integrations/buildkite/[REDACTED]"
  refute_output --partial "0123456789abcdef0123456789abcdef"
  unstub curl
}

@test "hides the token from url when Samson's response repeats it" {
  export BUILDKITE_PLUGIN_SAMSON_DEPLOY_URL="https://samson.example.com/integrations/buildkite/fedcba9876543210fedcba9876543210"

  stub curl "::cat > /dev/null ; echo 'Not found: /integrations/buildkite/fedcba9876543210fedcba9876543210' > /tmp/foo/samson_output ; echo 404"

  run $PWD/hooks/command

  assert_failure 1
  assert_output --partial "Not found: /integrations/buildkite/[REDACTED]"
  refute_output --partial "fedcba9876543210fedcba9876543210"
  unstub curl
}

@test "deletes its temporary directory" {
  stub curl "::cat > /dev/null ; echo 'curl_output' > /tmp/foo/samson_output ; echo 500"

  run $PWD/hooks/command

  assert_failure 2
  assert [ ! -e /tmp/foo ]
  unstub curl
}
