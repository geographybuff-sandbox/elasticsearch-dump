#!/bin/bash
E=http://localhost:9200; J='content-type: application/json'; cd "$1"
count () { curl -s -XPOST "$E/$1/_refresh" >/dev/null; curl -s "$E/$1/_search?size=0" | jq -c '.hits.total.value'; }
run () { timeout 100 node bin/elasticdump --type=data --delete --limit=10 --debug "$@" > out.log 2>&1; rc=$?; }
curl -s $E | jq -c .version.number
curl -s -XDELETE "$E/_data_stream/metrics1" >/dev/null; curl -s -XDELETE "$E/nos,moved" >/dev/null; curl -s -XDELETE "$E/nos" >/dev/null; curl -s -XDELETE "$E/moved" >/dev/null
echo "TEMPLATE $(curl -s -XPUT "$E/_index_template/m" -H "$J" -d '{"index_patterns":["metrics1"],"priority":500,"data_stream":{},"template":{"settings":{"index.mode":"time_series","index.routing_path":["host"]},"mappings":{"properties":{"@timestamp":{"type":"date"},"host":{"type":"keyword","time_series_dimension":true},"v":{"type":"double","time_series_metric":"gauge"}}}}}')"
for i in $(seq 25); do echo '{"create":{}}'; echo "{\"@timestamp\":\"$(date -u -d "-$i seconds" +%FT%TZ)\",\"host\":\"h$i\",\"v\":$i}"; done | curl -s -XPOST "$E/metrics1/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- | jq -c '{errors}'
echo "HIT $(curl -s "$E/metrics1/_search?size=1&seq_no_primary_term=true" | jq -c '.hits.hits[0]|{_index,_id,_seq_no,_primary_term}')"
rm -f o.json; run --input=$E/metrics1 --output=o.json; echo "RESULT tsdb_to_file rc=$rc in=$(count metrics1) lines=$(wc -l < o.json) $(grep -c 'dump complete' out.log) refused=$(grep -ci 'conflict\|illegal_argument\|refused' out.log)"
U=$(grep -o 'deleteUrl: .*' out.log | head -1 | cut -d' ' -f2); echo "DELETE $U -> $(curl -s -XDELETE "$U" | cut -c1-400)"
echo "CREATE $(curl -s -XPUT "$E/nos" -H "$J" -d '{"settings":{"index.disable_sequence_numbers":true,"index.seq_no.index_options":"doc_values_only"}}')"
for i in $(seq 25); do echo "{\"index\":{\"_id\":\"$i\"}}"; echo '{"v":1}'; done | curl -s -XPOST "$E/nos/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- | jq -c '{errors}'
run --input=$E/nos --output=$E/moved; echo "RESULT disabled_seq_no rc=$rc in=$(count nos) out=$(count moved) $(grep -c 'dump complete' out.log) $(grep '^kept' out.log)"
for i in $(seq 25); do echo '{"create":{}}'; echo "{\"@timestamp\":\"$(date -u -d "-$i seconds" +%FT%TZ)\",\"host\":\"h$i\",\"v\":$i}"; done | curl -s -XPOST "$E/metrics1/_bulk?refresh=true" -H 'content-type: application/x-ndjson' --data-binary @- | jq -c '{errors}'
curl -s -XDELETE "$E/moved" >/dev/null; b=$(count metrics1); run --input=$E/metrics1 --output=$E/moved; echo "RESULT tsdb_to_es rc=$rc before=$b in=$(count metrics1) out=$(count moved) $(grep '^kept' out.log)"
exit 0
