#!/bin/bash
E=http://localhost:9200; F=http://127.0.0.1:9200; J='content-type: application/json'; cd "$1"
major=$(curl -s $E | jq -r .version.number | cut -d. -f1); dist=$(curl -s $E | jq -r '.version.distribution // "es"')
OLD=0; [ "$dist" = es ] && [ "$major" -lt 7 ] && OLD=1
count () { curl -s -XPOST "$E/$1/_refresh" >/dev/null; curl -s "$E/$1/_search?size=0" | jq -c '.hits.total | if type == "object" then .value else . end'; }
new () { m='{"properties":{"test":{"type":"float"}}}'; [ $OLD = 1 ] && m="{\"doc\":$m}"; curl -s -XDELETE "$E/$1" >/dev/null; curl -s -XPUT "$E/$1" -H "$J" -d "{\"settings\":${2:-{\}},\"mappings\":$m}" | grep -o '"error".\{0,200\}'; }
seed () { for i in $(seq ${3:-1} ${4:-25}); do r=""; [ -n "$2" ] && r=",\"$([ "$major" -lt 7 ] && [ $OLD = 1 ] && echo _routing || echo routing)\":\"r$i\""; echo "{\"index\":{\"_index\":\"$1\",\"_id\":\"$i\"$r$([ $OLD = 1 ] && echo ',"_type":"doc"')}}"; echo "{\"test\":$i}"; done | curl -s -XPOST "$E/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- | jq -c '{errors}' | grep -v false; }
run () { timeout 100 node bin/elasticdump --type=data --delete --limit=${L:-10} "$@" > out.log 2> err.log; rc=$?; }
say () { echo "RESULT $1 rc=$rc $2 | $(grep '^kept' err.log | tr '\n' ';' | cut -c1-250)"; }
src () { curl -s "$E/$1/_search?size=100" | jq -c '[.hits.hits[]|[(._id|tonumber? // ._id),._source.test]]|sort'| cut -c1-420; }
T='doc._source.test=doc._source.test+1000'
new a; seed a; run --input=$E/a --output=$E/a --transform="$T"; say same "left=$(count a)"
new a; seed a; run --input=$E/a --output=$F/a --transform="$T"; say same_two_names "left=$(count a)"
new a; seed a; curl -s -XPOST "$E/_aliases" -H "$J" -d '{"actions":[{"add":{"index":"a","alias":"ali"}}]}' >/dev/null; run --input=$E/ali --output=$E/a --transform="$T"; say same_alias "left=$(count a)"
new a; seed a; L=3; run --input=$E/a --output=$E/a --concurrency=5 --transform='doc._id=String(+doc._id+1)'; L=10; say same_shift_id "left=$(count a) $(src a)"
new a; seed a; run --input=$E/a --output=$E/a --transform='doc._index="b";doc._id="n"+doc._id'; say same_new_id "left=$(count a)"
for t in external_gte external force; do new a; seed a; run --input=$E/a --output=$E/a --handleVersion --versionType=$t --searchBody='{"version":true,"query":{"match_all":{}}}' --transform="$T"; say same_handleVersion_$t "left=$(count a)"; done
for t in external_gte external force; do new a; new b; seed a; run --input=$E/a --output=$E/b --handleVersion --versionType=$t --searchBody='{"version":true,"query":{"match_all":{}}}'; say move_handleVersion_$t "in=$(count a) out=$(count b)"; done
new a; seed a; run --input=$E/a --output=$E/a --handleVersion --searchBody='{"version":true,"query":{"match_all":{}}}' --transform="$T"; say same_handleVersion "left=$(count a)"
new a; seed a; run --input=$E/a --output=$E/a --bulkAction=update --transform='if(+doc._id>12)doc._source.test=5000'; say same_update "left=$(count a)"
new a; seed a; run --input=$E/a --output=$E/a --bulkAction=create --transform="$T"; say same_create "left=$(count a)"
S='{"number_of_shards":5,"number_of_replicas":0}'
new a "$S"; new b; seed a r; run --input=$E/a --output=$E/b; say routed_no_flag "in=$(count a) out=$(count b)"
new a "$S"; new b; seed a r; run --input=$E/a --output=$E/b --delete-with-routing; say routed_flag "in=$(count a) out=$(count b)"
new a; new b; seed a; run --input=$E/a --output=$E/b --support-big-int --big-int-fields=test; say big_int "in=$(count a) out=$(count b)"
new a; new b; new c; seed a "" 1 10; seed b "" 1 10; run --input=$E/a,b --output=$E/a; say two_in_one "a=$(count a) b=$(count b)"
new a; seed a; rm -f o.json; run --input=$E/a '--output=$'; say stdout "in=$(count a) stdout_kept=$(grep -c kept out.log) lines=$(wc -l < out.log)"
if [ "$major" = 9 ]; then N='{"index.disable_sequence_numbers":true,"index.seq_no.index_options":"doc_values_only"}'
new n "$N"; seed n; run --input=$E/n --output=$F/n --transform="$T"; say nos_two_names "left=$(count n)"
curl -s -XPOST "$E/_aliases" -H "$J" -d '{"actions":[{"add":{"index":"n","alias":"nali"}}]}' >/dev/null; run --input=$E/nali --output=$E/n --transform="$T" --concurrency=4; say nos_alias "left=$(count n)"
run --input=$E/n '--output=$'; say nos_stdout "in=$(count n) stdout_kept=$(grep -c kept out.log)"
fi
exit 0
