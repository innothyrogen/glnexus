/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT MODULES / SUBWORKFLOWS / FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { GLNEXUS                } from '../modules/nf-core/glnexus/main'
include { BCFTOOLS_VIEW          } from '../modules/nf-core/bcftools/view/main'
include { BCFTOOLS_STATS         } from '../modules/nf-core/bcftools/stats/main'
include { MULTIQC                } from '../modules/nf-core/multiqc/main'
include { paramsSummaryMap       } from 'plugin/nf-schema'
include { paramsSummaryMultiqc   } from '../subworkflows/nf-core/utils_nfcore_pipeline'
include { softwareVersionsToYAML } from '../subworkflows/nf-core/utils_nfcore_pipeline'
include { methodsDescriptionText } from '../subworkflows/local/utils_nfcore_glnexus_test_pipeline'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    RUN MAIN WORKFLOW
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow GLNEXUS_TEST {

    take:
    ch_samplesheet // channel: [ val(meta), path(gvcf) ] read in from --input
    multiqc_config
    multiqc_logo
    outdir

    main:

    def ch_versions = channel.empty()
    def ch_multiqc_files = channel.empty()

    //
    // MODULE: GLnexus joint genotyping of all gVCFs into one cohort BCF
    //
    // One cohort per (run, caller): the same sample IDs occur in several runs, and
    // DeepVariant / HaplotypeCaller gVCFs need different GLnexus presets.
    // A preset name (e.g. 'gatk', 'DeepVariantWGS') is passed straight to --config
    // via ext.args; a custom .yml file is staged as an input instead.
    def caller_config = [
        deepvariant    : params.glnexus_config_deepvariant,
        haplotypecaller: params.glnexus_config,
    ]

    def ch_glnexus_input = ch_samplesheet
        .map { meta, gvcf -> [ [ meta.run, meta.caller ], gvcf ] }
        .groupTuple()
        .map { key, gvcfs ->
            def (run, caller) = key
            def config = caller_config[caller] ?: params.glnexus_config
            def is_custom = config ==~ /.*\.ya?ml$/
            def meta = [
                id            : "${params.cohort_name}_${run}_${caller}",
                run           : run,
                caller        : caller,
                glnexus_config: is_custom ? file(config).name : config,
            ]
            [ meta, gvcfs.sort { it.toString() }, is_custom ? file(config, checkIfExists: true) : [] ]
        }

    def ch_bed = params.glnexus_bed
        ? channel.value([ [ id: 'regions' ], file(params.glnexus_bed, checkIfExists: true) ])
        : channel.value([ [], [] ])

    GLNEXUS ( ch_glnexus_input, ch_bed )

    //
    // MODULE: Convert BCF to bgzipped VCF + tabix index
    //
    BCFTOOLS_VIEW (
        GLNEXUS.out.bcf.map { meta, bcf -> [ meta, bcf, [] ] },
        [],
        [],
        []
    )

    //
    // MODULE: Variant statistics of the joint-called VCF (picked up by MultiQC)
    //
    BCFTOOLS_STATS (
        BCFTOOLS_VIEW.out.vcf.join(BCFTOOLS_VIEW.out.index),
        [ [], [] ],
        [ [], [] ],
        [ [], [] ],
        [ [], [] ],
        [ [], [] ]
    )
    ch_multiqc_files = ch_multiqc_files.mix(BCFTOOLS_STATS.out.stats.map { _meta, stats -> stats })

    //
    // Collate and save software versions
    //
    def topic_versions = channel.topic("versions")
        .distinct()
        .branch { entry ->
            versions_file: entry instanceof Path
            versions_tuple: true
        }

    def topic_versions_string = topic_versions.versions_tuple
        .map { process, tool, version ->
            [ process[process.lastIndexOf(':')+1..-1], "  ${tool}: ${version}" ]
        }
        .groupTuple(by:0)
        .map { process, tool_versions ->
            tool_versions.unique().sort()
            "${process}:\n${tool_versions.join('\n')}"
        }

    def ch_collated_versions = softwareVersionsToYAML(ch_versions.mix(topic_versions.versions_file))
        .mix(topic_versions_string)
        .collectFile(
            storeDir: "${outdir}/pipeline_info",
            name:  'glnexus_test_software_'  + 'mqc_'  + 'versions.yml',
            sort: true,
            newLine: true
        )

    //
    // MODULE: MultiQC
    //
    ch_multiqc_files = ch_multiqc_files.mix(ch_collated_versions)
    def ch_summary_params = paramsSummaryMap(workflow, parameters_schema: "nextflow_schema.json")
    def ch_workflow_summary = channel.value(paramsSummaryMultiqc(ch_summary_params))
    ch_multiqc_files = ch_multiqc_files.mix(ch_workflow_summary.collectFile(name: 'workflow_summary_mqc.yaml'))
    MULTIQC(
        ch_multiqc_files.flatten().collect().map { files ->
            [
                [id: 'glnexus_test'],
                files,
                multiqc_config
                    ? file(multiqc_config, checkIfExists: true)
                    : file("${projectDir}/assets/multiqc_config.yml", checkIfExists: true),
                multiqc_logo ? file(multiqc_logo, checkIfExists: true) : [],
                [],
                [],
            ]
        }
    )
    emit:
    vcf            = BCFTOOLS_VIEW.out.vcf                                         // channel: [ val(meta), path(vcf.gz) ]
    multiqc_report = MULTIQC.out.report.map { _meta, report -> [report] }.toList() // channel: /path/to/multiqc_report.html
    versions       = ch_versions                 // channel: [ path(versions.yml) ]
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    THE END
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
