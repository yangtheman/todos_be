#!/usr/bin/env bash
# Exercises the Todo API contract (see API.md) against a freshly started server.
# Usage: ./smoke_test.sh http://localhost:8101
set -u
BASE="${1:?usage: smoke_test.sh <base-url>}"
PASS=0
FAIL=0

# request METHOD PATH [BODY] -> sets STATUS and BODY
request() {
  local method="$1" path="$2" data="${3:-}"
  local out
  if [[ -n "$data" ]]; then
    out=$(curl -s -w $'\n%{http_code}' -X "$method" -H 'content-type: application/json' -d "$data" "$BASE$path")
  else
    out=$(curl -s -w $'\n%{http_code}' -X "$method" "$BASE$path")
  fi
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
}

# json_get EXPR -> evaluates a Python expression against parsed BODY as `d`
json_get() {
  python3 -c "import json,sys; d=json.loads(sys.argv[1]); print($1)" "$BODY" 2>/dev/null
}

check() {
  local name="$1" cond="$2"
  if [[ "$cond" == "true" ]]; then
    PASS=$((PASS + 1)); echo "  ok   $name"
  else
    FAIL=$((FAIL + 1)); echo "  FAIL $name (status=$STATUS body=$BODY)"
  fi
}

is() { [[ "$1" == "$2" ]] && echo true || echo false; }

echo "Smoke testing $BASE"

request GET /todos
check "GET /todos empty -> 200" "$(is "$STATUS" 200)"
check "GET /todos empty -> []" "$(is "$(json_get 'len(d)')" 0)"

request POST /todos '{"title":"  Buy milk  ","description":"2% please"}'
check "POST /todos -> 201" "$(is "$STATUS" 201)"
check "POST id is 1" "$(is "$(json_get 'd["id"]')" 1)"
check "POST title trimmed" "$(is "$(json_get 'd["title"]')" "Buy milk")"
check "POST completed false" "$(is "$(json_get 'd["completed"]')" False)"
check "POST has timestamps" "$(is "$(json_get '"created_at" in d and "updated_at" in d')" True)"

request POST /todos '{"title":"Walk dog"}'
check "POST without description -> 201" "$(is "$STATUS" 201)"
check "description defaults to empty" "$(is "$(json_get 'repr(d["description"])')" "''")"

request POST /todos '{"title":"   "}'
check "POST blank title -> 400" "$(is "$STATUS" 400)"
check "400 has error field" "$(is "$(json_get '"error" in d')" True)"

request POST /todos "{\"title\":\"$(printf 'a%.0s' {1..201})\"}"
check "POST 201-char title -> 400" "$(is "$STATUS" 400)"

request POST /todos '{"description":"no title"}'
check "POST missing title -> 400" "$(is "$STATUS" 400)"

request POST /todos '{not json'
check "POST malformed JSON -> 400" "$(is "$STATUS" 400)"

request POST /todos '{"title":123}'
check "POST title wrong type -> 400" "$(is "$STATUS" 400)"

request GET /todos
check "GET /todos -> 2 items" "$(is "$(json_get 'len(d)')" 2)"
check "GET /todos sorted by id" "$(is "$(json_get '[t["id"] for t in d]')" "[1, 2]")"

request GET /todos/1
check "GET /todos/1 -> 200" "$(is "$STATUS" 200)"
check "GET /todos/1 title" "$(is "$(json_get 'd["title"]')" "Buy milk")"

request GET /todos/999
check "GET missing -> 404" "$(is "$STATUS" 404)"
check "404 has error field" "$(is "$(json_get '"error" in d')" True)"

request GET /todos/abc
check "GET non-integer id -> 400" "$(is "$STATUS" 400)"

request GET /todos/0
check "GET id 0 -> 400" "$(is "$STATUS" 400)"

request DELETE /todos/-1
check "DELETE negative id -> 400" "$(is "$STATUS" 400)"

request POST /todos '{"title":null}'
check "POST null title -> 400" "$(is "$STATUS" 400)"

request POST /todos '[1]'
check "POST non-object body -> 400" "$(is "$STATUS" 400)"

request PATCH /todos/1 '{"title":"Buy oat milk"}'
check "PATCH title -> 200" "$(is "$STATUS" 200)"
check "PATCH title applied" "$(is "$(json_get 'd["title"]')" "Buy oat milk")"
check "PATCH keeps description" "$(is "$(json_get 'd["description"]')" "2% please")"

request PATCH /todos/1 '{"completed":true}'
check "PATCH completed -> 200" "$(is "$STATUS" 200)"
check "PATCH marks done" "$(is "$(json_get 'd["completed"]')" True)"
check "PATCH keeps title" "$(is "$(json_get 'd["title"]')" "Buy oat milk")"

request PATCH /todos/1 '{"completed":false}'
check "PATCH reopen -> not completed" "$(is "$(json_get 'd["completed"]')" False)"

request PATCH /todos/1 '{"title":""}'
check "PATCH empty title -> 400" "$(is "$STATUS" 400)"

request PATCH /todos/1 '{"completed":"yes"}'
check "PATCH completed wrong type -> 400" "$(is "$STATUS" 400)"

request PATCH /todos/999 '{"completed":true}'
check "PATCH missing -> 404" "$(is "$STATUS" 404)"

request DELETE /todos/1
check "DELETE -> 204" "$(is "$STATUS" 204)"
check "DELETE empty body" "$(is "$BODY" "")"

request GET /todos/1
check "GET deleted -> 404" "$(is "$STATUS" 404)"

request DELETE /todos/1
check "DELETE again -> 404" "$(is "$STATUS" 404)"

request POST /todos '{"title":"Third"}'
check "ids never reused" "$(is "$(json_get 'd["id"]')" 3)"

echo "passed: $PASS  failed: $FAIL"
[[ $FAIL -eq 0 ]]
