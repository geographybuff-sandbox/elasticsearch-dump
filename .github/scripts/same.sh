#!/bin/bash
E=http://localhost:9200; J='content-type: application/json'; cd "$1"
count () { curl -s -XPOST "$E/$1/_refresh" >/dev/null; curl -s "$E/$1/_search?size=0" | jq -c '.hits.total.value'; }
curl -s -XDELETE "$E/nos" >/dev/null; curl -s -XDELETE "$E/ts" >/dev/null; curl -s -XDELETE "$E/plain" >/dev/null
curl -s -XPUT "$E/plain" >/dev/null
echo "CREATE $(curl -s -XPUT "$E/nos" -H "$J" -d '{"settings":{"index.disable_sequence_numbers":true,"index.seq_no.index_options":"doc_values_only"}}')"
echo "CREATE $(curl -s -XPUT "$E/ts" -H "$J" -d '{"settings":{"index.mode":"time_series","index.routing_path":["host"],"index.time_series.start_time":"2026-01-01T00:00:00Z","index.time_series.end_time":"2027-12-31T00:00:00Z"},"mappings":{"properties":{"@timestamp":{"type":"date"},"host":{"type":"keyword","time_series_dimension":true},"v":{"type":"double","time_series_metric":"gauge"}}}}')"
curl -s "$E/ts,nos/_settings?include_defaults=true&flat_settings=true" | jq -c 'to_entries[]|{index:.key, set:(.value.settings|with_entries(select(.key|test("sequence_numbers|seq_no|index.mode")))), default:(.value.defaults|with_entries(select(.key|test("sequence_numbers|seq_no|index.mode$"))))}' | sed 's/^/SETTINGS /'
for x in plain nos ts; do for i in $(seq 25); do echo '{"index":{}}'; echo "{\"@timestamp\":\"2026-12-01T00:00:$(printf %02d $i)Z\",\"host\":\"h$i\",\"v\":1}"; done | curl -s -XPOST "$E/$x/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- | jq -c '{errors}'
echo "HIT_BEFORE $x $(curl -s "$E/$x/_search?size=1&seq_no_primary_term=true&version=true" | jq -c '.hits.hits[0]|{_id,_seq_no,_primary_term,_version}')"
b=$(count $x); timeout 100 node bin/elasticdump --type=data --delete --debug --limit=10 --input=$E/$x --output=$E/$x --transform='doc._source.v=2' > out.log 2>&1; rc=$?
echo "RESULT same_index_$x rc=$rc before=$b after=$(count $x) wrote=$(grep -o 'Total Writes: .*' out.log) rewritten=$(curl -s "$E/$x/_search?size=100" | jq -c '[.hits.hits[]|select(._source.v==2)]|length') $(grep '^kept' out.log)"
U=$(grep -o 'deleteUrl: .*' out.log | head -1 | cut -d' ' -f2); [ -n "$U" ] && echo "REPEATED_DELETE $x $U -> $(curl -s -XDELETE "$U" | cut -c1-300)"; done
# resume with a scroll id, written back to the same index: 25 documents, the first page of 10 was read before
curl -s -XDELETE "$E/plain" >/dev/null; for i in $(seq 25); do echo '{"index":{}}'; echo '{"v":1}'; done | curl -s -XPOST "$E/plain/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- >/dev/null
S=$(curl -s "$E/plain/_search?scroll=5m&size=10" | jq -r ._scroll_id); timeout 100 node bin/elasticdump --type=data --delete --limit=10 --input=$E/plain --output=$E/plain --transform='doc._source.v=2' --scrollId="$S" > out.log 2>&1; rc=$?
echo "RESULT same_index_scrollId rc=$rc after=$(count plain) $(grep -o 'Total Writes: .*' out.log) $(grep '^kept' out.log)"
exit 0
