#!/usr/bin/env bash
# Build a samplesheet from a directory laid out as
#   <base_dir>/<run>/<caller>/<sample>/<file>
# Run, caller and sample are taken from the folder names. In each sample folder exactly one
# file must match the caller's glob, set through environment variables (same defaults as the
# pipeline's --gvcf_glob_<caller> parameters):
#   CALLERS                    comma-separated caller folders  (default: deepvariant,haplotypecaller)
#   GVCF_GLOB_DEEPVARIANT      file glob for deepvariant       (default: *.g.vcf.gz)
#   GVCF_GLOB_HAPLOTYPECALLER  file glob for haplotypecaller   (default: *.g.vcf.gz)
#
# The pipeline can do this itself with --input_dir; use this script to inspect or edit the
# samplesheet before running with --input.
#
# Usage: [GVCF_GLOB_HAPLOTYPECALLER='*.haplotypecaller.vcf.gz'] bin/make_samplesheet.sh <base_dir> [output.csv]
set -euo pipefail
shopt -s nullglob

base_dir="${1:?Usage: $0 <base_dir> [output.csv]}"
out="${2:-/dev/stdout}"
base_dir="$(cd "$base_dir" && pwd)"
IFS=',' read -r -a callers <<< "${CALLERS:-deepvariant,haplotypecaller}"

rows=()
errors=0
for caller in "${callers[@]}"; do
    var="GVCF_GLOB_${caller^^}"
    glob="${!var:-*.g.vcf.gz}"
    for sample_dir in "$base_dir"/*/"$caller"/*/; do
        sample_dir="${sample_dir%/}"
        matches=("$sample_dir"/$glob)
        if (( ${#matches[@]} != 1 )); then
            echo "ERROR: $sample_dir: expected 1 file matching '$glob', found ${#matches[@]}" >&2
            errors=1
            continue
        fi
        sample="$(basename "$sample_dir")"
        run="$(basename "$(dirname "$(dirname "$sample_dir")")")"
        rows+=("${sample},${run},${caller},${matches[0]}")
    done
done

(( errors == 0 )) || exit 1

{
    echo "sample,run,caller,gvcf"
    printf '%s\n' "${rows[@]}" | sort -t, -k2,2 -k3,3 -k1,1
} > "$out"

if [[ "$out" != /dev/stdout ]]; then
    echo "Wrote ${#rows[@]} rows to $out" >&2
fi
