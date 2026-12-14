# innothyrogen/glnexus

## Introduction

**innothyrogen/glnexus** is a Nextflow pipeline that joint-genotypes per-sample variant files from DeepVariant and/or GATK HaplotypeCaller with [GLnexus](https://github.com/dnanexus-rnd/GLnexus). It produces one multi-sample VCF per sequencing run and caller.

### Pipeline steps

1. **Group inputs into cohorts.** Samples are grouped by `(run, caller)`. Each group is one cohort, named `<cohort_name>_<run>_<caller>`.
2. **Joint genotyping** ([`GLnexus`](https://github.com/dnanexus-rnd/GLnexus)). One BCF is produced per cohort. The GLnexus preset depends on the caller:

   | Caller            | Parameter                      | Default          |
   | ----------------- | ------------------------------ | ---------------- |
   | `deepvariant`     | `--glnexus_config_deepvariant` | `DeepVariantWGS` |
   | `haplotypecaller` | `--glnexus_config`             | `gatk`           |

3. **Convert to VCF** ([`bcftools view`](https://samtools.github.io/bcftools/)). Each BCF becomes a bgzipped VCF with a `.tbi` index.
4. **Variant statistics** ([`bcftools stats`](https://samtools.github.io/bcftools/)).
5. **Report** ([`MultiQC`](http://multiqc.info/)).

## Input

Give exactly one of `--input_dir` or `--input`.

### Option A: a directory (`--input_dir`)

The directory must be laid out as `<input_dir>/<run>/<caller>/<sample>/<file>`:

```
input_dir/
├── V350441103/
│   ├── deepvariant/
│   │   └── INTHY0159/
│   │       └── INTHY0159.deepvariant.g.vcf.gz
│   └── haplotypecaller/
│       └── INTHY0159/
│           └── INTHY0159.haplotypecaller.vcf.gz
└── V350441358/
    └── ...
```

Run, caller and sample names are taken from the folder names. Each sample folder must contain exactly one file matching the glob for its caller.

| Parameter                     | Default       | Description                                                       |
| ----------------------------- | ------------- | ----------------------------------------------------------------- |
| `--callers`                   | `deepvariant` | Comma-separated caller folders to use, e.g. `deepvariant,haplotypecaller` |
| `--gvcf_glob_deepvariant`     | `*.g.vcf.gz`  | File to pick in each DeepVariant sample folder                    |
| `--gvcf_glob_haplotypecaller` | `*.g.vcf.gz`  | File to pick in each HaplotypeCaller sample folder                |

### Option B: a samplesheet (`--input`)

```csv
sample,run,caller,gvcf
INTHY0159,V350441103,deepvariant,/path/to/INTHY0159.deepvariant.g.vcf.gz
INTHY0160,V350441103,deepvariant,/path/to/INTHY0160.deepvariant.g.vcf.gz
```

| Column   | Required | Description                                                       |
| -------- | -------- | ----------------------------------------------------------------- |
| `sample` | yes      | Sample ID (no spaces)                                             |
| `run`    | no       | Sequencing run / flowcell; default `run1`                         |
| `caller` | no       | `deepvariant` or `haplotypecaller`; default `haplotypecaller`     |
| `gvcf`   | yes      | Path to the file (`.g.vcf.gz`, `.gvcf.gz`, `.vcf.gz` or `.vcf`)   |

`bin/make_samplesheet.sh <input_dir> samplesheet.csv` builds a samplesheet from a directory laid out as in Option A.

### Other options

| Parameter       | Default  | Description                              |
| --------------- | -------- | ---------------------------------------- |
| `--glnexus_bed` | none     | BED file to restrict genotyping to regions |
| `--cohort_name` | `cohort` | Prefix for output file names             |

## Output

```
<outdir>/
├── joint_vcf/
│   ├── <cohort_name>_<run>_<caller>.vcf.gz
│   └── <cohort_name>_<run>_<caller>.vcf.gz.tbi
├── bcftools_stats/
│   └── <cohort_name>_<run>_<caller>.bcftools_stats.txt
├── multiqc/
│   └── multiqc_report.html
└── pipeline_info/
```

| Folder           | Contents                                              |
| ---------------- | ----------------------------------------------------- |
| `joint_vcf`      | Joint-genotyped multi-sample VCF per cohort, with index |
| `bcftools_stats` | Variant counts (SNPs, indels, multiallelic sites, Ti/Tv) |
| `multiqc`        | Summary report                                        |
| `pipeline_info`  | Execution report, timeline, trace and software versions |

## Usage

```bash
nextflow run innothyrogen/glnexus \
   -profile <docker/singularity/conda/...> \
   --input_dir /path/to/input_dir \
   --callers deepvariant \
   --outdir <OUTDIR>
```

Test run:

```bash
nextflow run innothyrogen/glnexus -profile test,docker --outdir results_test
```

### Commands used for the DeepVariant / HaplotypeCaller benchmark

Set these once, for your own locations:

```bash
PROJECT_DIR=/path/to/glnexus               # this pipeline's directory
INPUT_DIR=/path/to/benchmarking_DV_HC            # <run>/<caller>/<sample>/<file>
HC_RUN_DIR=/path/to/hc_run                       # separate launch directory for the HC run

conda activate nextflow
```

DeepVariant:

```bash
cd "$PROJECT_DIR"

nextflow run "$PROJECT_DIR" \
  -profile conda \
  --input_dir "$INPUT_DIR" \
  --callers deepvariant \
  --outdir results_deepvariant
```

HaplotypeCaller (separate launch directory, reusing the conda environments built by the DeepVariant run):

```bash
mkdir -p "$HC_RUN_DIR" && cd "$HC_RUN_DIR"
export NXF_CONDA_CACHEDIR="$PROJECT_DIR/work/conda"

nextflow run "$PROJECT_DIR" \
  -profile conda \
  --input_dir "$INPUT_DIR" \
  --callers haplotypecaller \
  --gvcf_glob_haplotypecaller '*.haplotypecaller.vcf.gz' \
  --outdir results_haplotypecaller
```

## Credits

innothyrogen/glnexus was originally written by nv.

## Citations

- **GLnexus**: Yun T, Li H, Chang PC, Lin MF, Carroll A, McLean CY. Accurate, scalable cohort variant calls using DeepVariant and GLnexus. _Bioinformatics_ 2021. doi: [10.1093/bioinformatics/btaa1081](https://doi.org/10.1093/bioinformatics/btaa1081)
- **BCFtools**: Danecek P, et al. Twelve years of SAMtools and BCFtools. _GigaScience_ 2021. doi: [10.1093/gigascience/giab008](https://doi.org/10.1093/gigascience/giab008)
- **MultiQC**: Ewels P, et al. MultiQC: summarize analysis results for multiple tools and samples in a single report. _Bioinformatics_ 2016. doi: [10.1093/bioinformatics/btw354](https://doi.org/10.1093/bioinformatics/btw354)
- **nf-core**: Ewels P, et al. The nf-core framework for community-curated bioinformatics pipelines. _Nat Biotechnol._ 2020. doi: [10.1038/s41587-020-0439-x](https://dx.doi.org/10.1038/s41587-020-0439-x)
