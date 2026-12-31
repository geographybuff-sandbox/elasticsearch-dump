#!/bin/bash
# review.sh <clone>
E=http://localhost:9200; J='content-type: application/json'; cd "$1"
major=$(curl -s $E | jq -r .version.number | cut -d. -f1); dist=$(curl -s $E | jq -r '.version.distribution // "es"')
OLD=0; [ "$dist" = es ] && [ "$major" -lt 7 ] && OLD=1
count () { curl -s -XPOST "$E/$1/_refresh" >/dev/null; curl -s "$E/$1/_search?size=0" | jq -c '.hits.total | if type == "object" then .value else . end'; }
make () { m="{\"properties\":{\"test\":{\"type\":\"$2\"}}}"; [ $OLD = 1 ] && m="{\"doc\":$m}"; curl -s -XDELETE "$E/$1" >/dev/null; curl -s -XPUT "$E/$1" -H "$J" -d "{\"mappings\":$m}" >/dev/null; }
seed () { for i in $(seq ${3:-1} ${4:-25}); do echo "{\"index\":{\"_index\":\"$1\",\"_id\":\"$i\"$([ $OLD = 1 ] && echo ',"_type":"doc"')}}"; echo "{\"test\":$2}"; done | curl -s -XPOST "$E/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- | jq -c '{errors}' | grep -v false; }
fresh () { make test1 float; make test2 float; seed test1 0.5; }
run () { timeout 100 node bin/elasticdump --type=data --delete --limit=${L:-10} "$@" > out.log 2>&1; rc=$?; }
say () { echo "RESULT $1 rc=$rc $2 kept=$(grep -c 'kept ' out.log) complete=$(grep -c 'dump complete' out.log) $(grep '^kept' out.log | tr '\n' ';')"; }
io () { echo "in=$(count test1) out=$(count test2)"; }
I=--input=$E/test1; O=--output=$E/test2
fresh; run $I $O; say fits "$(io)"
fresh; make test2 boolean; run $I $O; say mismatch "$(io)"
fresh; L=1000; run $I $O --size=7; L=10; say size7 "$(io)"
fresh; run $I $O --offset=5; say offset5 "$(io)"
fresh; run $I $O --transform='doc._id="x"+doc._id'; say transform_id "$(io)"
fresh; run $I $O --transform='delete doc._id'; say transform_no_id "$(io)"
fresh; rm -f o.json; run $I --output=o.json --sourceOnly; say sourceOnly "in=$(count test1) lines=$(wc -l < o.json)"
fresh; L=2; run $I $O --concurrency=5; L=10; say concurrency5 "$(io)"
fresh; curl -s -XPOST "$E/_aliases" -H "$J" -d '{"actions":[{"add":{"index":"test1","alias":"ali"}}]}' >/dev/null; run --input=$E/ali $O; say alias "$(io)"
fresh; curl -s -XDELETE "$E/multi1,multi2" >/dev/null; for k in multi1 multi2; do make $k float; done; seed multi1 1 1 10; seed multi2 1 11 20; run --input=$E/multi1,multi2 $O; say two_indexes "in=$(count multi1),$(count multi2) out=$(count test2)"
fresh; run $I $O --searchBody='{"version":true,"query":{"match_all":{}}}'; say body_version "$(io)"
fresh; run $I $O --searchBody='{"version":true,"seq_no_primary_term":true,"query":{"match_all":{}}}'; say body_both "$(io)"
for p in version seq_no_primary_term; do fresh; rm -f o.json; run $I --output=o.json --input-params="{\"$p\":\"true\"}"; say params_$p "in=$(count test1) lines=$(wc -l < o.json) _version=$(grep -c '"_version"' o.json) _seq_no=$(grep -c _seq_no o.json)"; done
fresh; rm -f o.json; run $I --output=o.json; say plain_file "in=$(count test1) lines=$(wc -l < o.json) _version=$(grep -c '"_version"' o.json) _seq_no=$(grep -c _seq_no o.json)"
fresh; seed test2 0.5 1 4; run $I $O --bulkAction=create; a=$(io); run $I $O --bulkAction=create; say create_twice "first:$a second:$(io)"
fresh; run $I $O --force-os-version=6.8.0; say force_os_6 "$(io)"
fresh; run --input=http://localhost:9201/test1 $O; say no_version_gateway "$(io)"
fresh; timeout 100 node bin/elasticdump --type=data --delete --limit=10 $I '--output=$' > s.json 2>out.log; rc=$?; say stdout "in=$(count test1) lines=$(wc -l < s.json)"
fresh; timeout 100 node bin/elasticdump --type=data --delete --limit=10 $I '--output=$' > /dev/full 2>out.log; rc=$?; say stdout_devfull "in=$(count test1)"
fresh; timeout 100 node bin/elasticdump --type=data --delete --limit=10 $I '--output=$' 2>out.log | head -n 1 > s.json; rc=${PIPESTATUS[0]}; say stdout_head1 "in=$(count test1) lines=$(wc -l < s.json)"
fresh; curl -s -XPUT "$E/_ingest/pipeline/dropper" -H "$J" -d '{"processors":[{"drop":{}}]}' >/dev/null; run $I $O --output-params='{"pipeline":"dropper"}'; say pipeline_drop "$(io)"
if [ $major -ge 8 ] || [ $dist = opensearch ]; then curl -s -XDELETE "$E/_data_stream/ds1" >/dev/null; curl -s -XPUT "$E/_index_template/ds" -H "$J" -d '{"index_patterns":["ds*"],"data_stream":{}}' >/dev/null
for i in 1 2 3; do curl -s -XPOST "$E/ds1/_doc?refresh=true" -H "$J" -d '{"@timestamp":"2026-01-01T00:00:00Z","test":1}' >/dev/null; done; fresh; run --input=$E/ds1 $O; say data_stream "in=$(count ds1) out=$(count test2)"; fi
exit 0
