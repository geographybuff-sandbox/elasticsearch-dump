#!/bin/bash
# darky.sh <clone>: issue 314 and two controls against a real Elasticsearch on port 9200 (needs curl, jq, node)
E=http://localhost:9200; J='content-type: application/json'; cd "$1"
count () { curl -s -XPOST "$E/$1/_refresh" >/dev/null; curl -s "$E/$1/_search?size=0" | jq '.hits.total.value // .hits.total'; }
major=$(curl -s $E | jq -r .version.number | cut -d. -f1)
make () { # index type
  curl -s -XDELETE "$E/$1" >/dev/null
  m="{\"properties\":{\"test\":{\"type\":\"$2\"}}}"; [ "$major" -lt 7 ] && m="{\"_doc\":$m}"
  curl -s -XPUT "$E/$1" -H "$J" -d "{\"mappings\":$m}" >/dev/null; }
seed () { for i in $(seq 1 25); do echo "{\"index\":{\"_index\":\"$1\",\"_id\":\"$i\"$([ "$major" -lt 7 ] && echo ',"_type":"_doc"')}}"; echo "{\"test\":$2}"; done | curl -s -XPOST "$E/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- | jq -c '{errors}'; }
run () { node bin/elasticdump --type=data --delete --limit=10 "$@" > out.log 2>&1; echo "  exit $?"; grep -E 'Total Writes|dump complete|kept' out.log | sort | uniq -c; }
echo "== issue 314: float to boolean"; make test1 float; make test2 boolean; seed test1 0.5; run --input=$E/test1 --output=$E/test2; echo "  RESULT float_to_boolean input=$(count test1) output=$(count test2)"
echo "== control: a mapping that fits"; make test1 float; make test2 float; seed test1 0.5; run --input=$E/test1 --output=$E/test2; echo "  RESULT fits input=$(count test1) output=$(count test2)"
echo "== control: a file"; make test1 float; seed test1 0.5; rm -f o.json; run --input=$E/test1 --output=o.json; echo "  RESULT file input=$(count test1) output=$(wc -l < o.json)"
echo "== written back to the same index"; make test1 float; seed test1 0.5; run --input=$E/test1 --output=$E/test1 --transform='doc._source.test=1.5'; echo "  RESULT same_index input=$(count test1)"
