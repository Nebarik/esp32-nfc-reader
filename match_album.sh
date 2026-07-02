#!/bin/bash

################# EDIT THIS SECTION #########################

# HA Configuration
home_assistant=http://192.168.0.x:8123/
INPUT_FILE="/path/to/homeassistant/.storage/core.entity_registry"
OUTPUT_FILE=tags.json
map_output=media_map.yaml
hatoken=
automationid=

# MA Configuration
music_assistant=http://192.168.0.x:8095/
token=

################################3###########################

### Script
echo "Extracting tags from '$INPUT_FILE'..." >&2
TEMP_OUT=$(mktemp)
trap 'rm -f "$TEMP_OUT"' EXIT

if jq '[.data.entities[] | select(.platform == "tag") | {name, unique_id}]' "$INPUT_FILE" > "$TEMP_OUT"; then
    mv "$TEMP_OUT" "$OUTPUT_FILE"
    echo "Successfully exported tags to '$OUTPUT_FILE'" >&2
else
    echo "Error: Failed to process JSON file." >&2
    exit 1
fi

### Match albums
echo "Fetching library albums from Music Assistant..."
all_albums_temp=$(mktemp)
trap 'rm -f "$all_albums_temp"' EXIT

base_url="${music_assistant%/}"
curl -s -X POST \
  -H "Authorization: Bearer $token" \
  -H "Content-Type: application/json" \
  -d '{"command": "music/albums/library_items", "args": {"limit": 2000}}' \
  "$base_url/api" > "$all_albums_temp"

if [ ! -s "$all_albums_temp" ] || grep -q "Authentication required" "$all_albums_temp" || grep -q "Internal server error" "$all_albums_temp"; then
  echo "Error: Failed to fetch albums from Music Assistant. Please check connection and token." >&2
  cat "$all_albums_temp" >&2
  exit 1
fi

echo "Matching albums and generating $map_output..."
python3 - "$OUTPUT_FILE" "$all_albums_temp" "$map_output" << 'EOF'
import sys
import json
import re
import difflib
import unicodedata

MODIFIERS = {'soundtrack', 'score', 'music', 'original', 'theme', 'album', 'greatest', 'hits', 'volume', 'vol', 'ep', 'lp', 'single', 'version'}
STOPWORDS = {'the', 'of', 'in', 'and', 'a', 'an', 'to', 'for', 'by', 'from', 'with', 'on', 'at'}

def normalize(s):
    # Convert unicode accents to ascii (e.g. Pokémon -> Pokemon)
    s = unicodedata.normalize('NFKD', s)
    s = s.encode('ascii', 'ignore').decode('utf-8')
    s = s.lower()
    s = s.replace('-', ' ')
    s = s.replace('.', '')
    # Remove any other non-alphanumeric characters
    s = re.sub(r'[^a-z0-9\s]', ' ', s)
    # Split into words
    return [w for w in s.split() if w]

def get_words_split(name):
    words = normalize(name)
    core = [w for w in words if w not in STOPWORDS and w not in MODIFIERS]
    modifiers = [w for w in words if w in MODIFIERS]
    return words, core, modifiers

def check_word_match(w1, w2):
    if w1 == w2:
        return True
    ratio = difflib.SequenceMatcher(None, w1, w2).ratio()
    return ratio >= 0.8

def match_score(tag_name, album_name):
    tag_words, tag_core, tag_mods = get_words_split(tag_name)
    album_words, album_core, album_mods = get_words_split(album_name)
    
    tag_norm = ' '.join(tag_words)
    album_norm = ' '.join(album_words)
    
    # Exact match (normalized)
    if tag_norm == album_norm:
        return 100.0
        
    # Count core words of tag that are matched in album
    matched_core = 0
    for tc in tag_core:
        if any(check_word_match(tc, ac) for ac in album_words):
            matched_core += 1
            
    # Count modifier words of tag matched in album
    matched_mods = 0
    for tm in tag_mods:
        if any(check_word_match(tm, am) for am in album_words):
            matched_mods += 1
            
    # Core recall check
    if tag_core:
        core_recall = matched_core / len(tag_core)
        if len(tag_core) <= 2 and matched_core < len(tag_core):
            return 0.0
        if core_recall < 0.7:
            return 0.0
    else:
        core_recall = 1.0
        
    total_tag_words = len(tag_core) + len(tag_mods)
    total_matched = matched_core + matched_mods
    total_recall = total_matched / total_tag_words if total_tag_words else 0.0
    precision = total_matched / len(album_words) if album_words else 0.0
    
    score = (core_recall * 5.0) + (total_recall * 3.0) + (precision * 2.0)
    
    if tag_norm in album_norm:
        score += 1.0
        
    seq_ratio = difflib.SequenceMatcher(None, tag_norm, album_norm).ratio()
    score += seq_ratio * 2.0
    
    if tag_mods:
        mod_recall = matched_mods / len(tag_mods)
        score += mod_recall * 2.0
        
    return score

def main():
    tag_file = sys.argv[1]
    albums_file = sys.argv[2]
    out_file = sys.argv[3]
    log_file = "nomatch.log"
    
    with open(tag_file, 'r') as f:
        tags = json.load(f)
        
    with open(albums_file, 'r') as f:
        albums = json.load(f)
        
    results = {}
    no_matches = []
    for tag in tags:
        tag_name = tag['name']
        tag_id = tag['unique_id']
        
        best_album = None
        best_score = -1.0
        
        for album in albums:
            album_name = album['name']
            score = match_score(tag_name, album_name)
            if score > best_score:
                best_score = score
                best_album = album
            elif score == best_score and best_album is not None:
                if len(album_name) < len(best_album['name']):
                    best_album = album
                    
        if best_album and best_score >= 4.0:
            results[tag_id] = best_album['uri']
        else:
            no_matches.append(tag_name)
            
    with open(out_file, 'w') as f:
        f.write("    {{\n")
        f.write("      {\n")
        items = list(results.items())
        for idx, (tag_id, album_uri) in enumerate(items):
            comma = "," if idx < len(items) - 1 else ""
            f.write(f'        "{tag_id}": "{album_uri}"{comma}\n')
        f.write("      }\n")
        f.write("    }}\n")
        
    with open(log_file, 'w') as f:
        for name in no_matches:
            f.write(f"{name}\n")
            
if __name__ == '__main__':
    main()
EOF

echo "Done! Generated $map_output"

echo "Generating playcd.yaml..."
cat play-template.yaml "$map_output" > playcd.yaml
echo "Done! Generated playcd.yaml"


### Send to HA
base_url="${home_assistant%/}"
python3 -c 'import sys, yaml, json; print(json.dumps(yaml.safe_load(sys.stdin.read())))' < playcd.yaml | curl -sS -X POST \
  -H "Authorization: Bearer $hatoken" \
  -H "Content-Type: application/json" \
  -d @- \
  "$base_url/api/config/automation/config/$automationid"

echo "Updated automation"
