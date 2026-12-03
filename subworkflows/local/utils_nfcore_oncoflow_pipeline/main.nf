//
// Subworkflow with functionality specific to the Clinical-Genomics/oncoflow pipeline
//

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT FUNCTIONS / MODULES / SUBWORKFLOWS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

include { UTILS_NFSCHEMA_PLUGIN     } from '../../nf-core/utils_nfschema_plugin'
include { paramsSummaryMap          } from 'plugin/nf-schema'
include { samplesheetToList         } from 'plugin/nf-schema'
include { paramsHelp                } from 'plugin/nf-schema'
include { completionEmail           } from '../../nf-core/utils_nfcore_pipeline'
include { completionSummary         } from '../../nf-core/utils_nfcore_pipeline'
include { UTILS_NFCORE_PIPELINE     } from '../../nf-core/utils_nfcore_pipeline'
include { UTILS_NEXTFLOW_PIPELINE   } from '../../nf-core/utils_nextflow_pipeline'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    SUBWORKFLOW TO INITIALISE PIPELINE
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow PIPELINE_INITIALISATION {

    take:
    version           // boolean: Display version and exit
    validate_params   // boolean: Boolean whether to validate parameters against the schema at runtime
    monochrome_logs   // boolean: Do not use coloured log outputs
    nextflow_cli_args //   array: List of positional nextflow CLI args
    outdir            //  string: The output directory where the results will be saved
    help              // boolean: Display help message and exit
    help_full         // boolean: Show the full help message
    show_hidden       // boolean: Show hidden parameters in the help message

    main:

    ch_versions = channel.empty()

    //
    // Print version and exit if required and dump pipeline parameters to JSON file
    //
    UTILS_NEXTFLOW_PIPELINE (
        version,
        true,
        outdir,
        workflow.profile.tokenize(',').intersect(['conda', 'mamba']).size() >= 1
    )

    //
    // Validate parameters and generate parameter summary to stdout
    //

    def before_text = ""
    def after_text = ""
    if (monochrome_logs) {
        before_text = before_text.replaceAll(/\033\[[0-9;]*m/, '')
    }

    command = "nextflow run ${workflow.manifest.name} -profile <docker/singularity/.../institute> --input samplesheet.csv --outdir <OUTDIR>"

    UTILS_NFSCHEMA_PLUGIN (
        workflow,
        validate_params,
        null,
        help,
        help_full,
        show_hidden,
        before_text,
        after_text,
        command,
        false
    )

    //
    // Check config provided to the pipeline
    //
    UTILS_NFCORE_PIPELINE (
        nextflow_cli_args
    )

    emit:
    versions    = ch_versions
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    SUBWORKFLOW FOR PIPELINE COMPLETION
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow PIPELINE_COMPLETION {

    take:
    email           //  string: email address
    email_on_fail   //  string: email address sent on pipeline failure
    plaintext_email // boolean: Send plain-text email instead of HTML
    outdir          //    path: Path to output directory where results will be published
    monochrome_logs // boolean: Disable ANSI colour codes in log output

    main:
    summary_params = paramsSummaryMap(workflow, parameters_schema: "nextflow_schema.json")

    //
    // Completion email and summary
    //
    workflow.onComplete {
        if (email || email_on_fail) {
            completionEmail(
                summary_params,
                email,
                email_on_fail,
                plaintext_email,
                outdir,
                monochrome_logs,
                []
            )
        }

        completionSummary(monochrome_logs)

    }

    workflow.onError {
        log.error "Pipeline failed. Please refer to troubleshooting docs for common issues: https://nf-co.re/docs/running/troubleshooting"
    }
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

//
// Validate channels from input samplesheet
//
def validateInputSamplesheet(input) {
    def (metas, fastqs) = input[1..2]

    // Check that multiple runs of the same sample are of the same datatype i.e. single-end / paired-end
    def endedness_ok = metas.collect{ meta -> meta.single_end }.unique().size == 1
    if (!endedness_ok) {
        error("Please check input samplesheet -> Multiple runs of a sample must be of the same datatype i.e. single-end or paired-end: ${metas[0].id}")
    }

    return [ metas[0], fastqs ]
}
//
// Generate methods description for MultiQC
//
def toolCitationText() {
    // TODO nf-core: Optionally add in-text citation tools to this list.
    // Can use ternary operators to dynamically construct based conditions, e.g. params["run_xyz"] ? "Tool (Foo et al. 2023)" : "",
    // Uncomment function in methodsDescriptionText to render in MultiQC report
    def citation_text = [
            "Tools used in the workflow included:",
            "."
        ].join(' ').trim()

    return citation_text
}

def toolBibliographyText() {
    // TODO nf-core: Optionally add bibliographic entries to this list.
    // Can use ternary operators to dynamically construct based conditions, e.g. params["run_xyz"] ? "<li>Author (2023) Pub name, Journal, DOI</li>" : "",
    // Uncomment function in methodsDescriptionText to render in MultiQC report
    def reference_text = [
        ].join(' ').trim()

    return reference_text
}

def methodsDescriptionText(mqc_methods_yaml) {
    // Convert  to a named map so can be used as with familiar NXF ${workflow} variable syntax in the MultiQC YML file
    def meta = [:]
    meta.workflow = workflow.toMap()
    meta["manifest_map"] = workflow.manifest.toMap()

    // Pipeline DOI
    if (meta.manifest_map.doi) {
        // Using a loop to handle multiple DOIs
        // Removing `https://doi.org/` to handle pipelines using DOIs vs DOI resolvers
        // Removing ` ` since the manifest.doi is a string and not a proper list
        def temp_doi_ref = ""
        def manifest_doi = meta.manifest_map.doi.tokenize(",")
        manifest_doi.each { doi_ref ->
            temp_doi_ref += "(doi: <a href=\'https://doi.org/${doi_ref.replace("https://doi.org/", "").replace(" ", "")}\'>${doi_ref.replace("https://doi.org/", "").replace(" ", "")}</a>), "
        }
        meta["doi_text"] = temp_doi_ref.substring(0, temp_doi_ref.length() - 2)
    } else meta["doi_text"] = ""
    meta["nodoi_text"] = meta.manifest_map.doi ? "" : "<li>If available, make sure to update the text to include the Zenodo DOI of version of the pipeline used. </li>"

    // Tool references
    meta["tool_citations"] = ""
    meta["tool_bibliography"] = ""

    // TODO nf-core: Only uncomment below if logic in toolCitationText/toolBibliographyText has been filled!
    // meta["tool_citations"] = toolCitationText().replaceAll(", \\.", ".").replaceAll("\\. \\.", ".").replaceAll(", \\.", ".")
    // meta["tool_bibliography"] = toolBibliographyText()


    def methods_text = mqc_methods_yaml.text

    def engine =  new groovy.text.SimpleTemplateEngine()
    def description_html = engine.createTemplate(methods_text).make(meta)

    return description_html.toString()
}
//
// Generate params lists for each pipeline
//
def getOncoanalyserParamsList(val_oncoanalyser_mode, val_oncoanalyser_genome, val_oncoanalyser_create_stub_placeholders) {
    return [
        "mode: $val_oncoanalyser_mode",
        "genome: $val_oncoanalyser_genome",
        "create_stub_placeholders: $val_oncoanalyser_create_stub_placeholders"
    ]
}

def getOncorefinerParamsList(case_id, ch_oncoanalyser_output, sample_id_normal, sample_id_tumor, sex, subject_id) {
    // Generate a parameters file for the oncorefiner pipeline based on metadata parameters and the output of the oncoanalyser pipeline.

    ch_oncoanalyser_output.map { oncoanalyser_output_dir ->
        def amber_baf_tsv_gz = oncoanalyser_output_dir.resolve("${case_id}/amber/${sample_id_tumor}.amber.baf.tsv.gz")
        def bam_normal_path = sample_id_normal ? oncoanalyser_output_dir.resolve("${case_id}/alignments/${sample_id_normal}/${sample_id_normal}.redux.bam") : ''
        def bai_normal_path = sample_id_normal ? oncoanalyser_output_dir.resolve("${case_id}/alignments/${sample_id_normal}/${sample_id_normal}.redux.bam.bai") : ''
        def bam_tumor_path  = oncoanalyser_output_dir.resolve("${case_id}/alignments/${sample_id_tumor}/${sample_id_tumor}.redux.bam")
        def bai_tumor_path  = oncoanalyser_output_dir.resolve("${case_id}/alignments/${sample_id_tumor}/${sample_id_tumor}.redux.bam.bai")
        def cnv_gene_tsv = oncoanalyser_output_dir.resolve("${case_id}/purple/${sample_id_tumor}.purple.cnv.gene.tsv")
        def cnv_segment_tsv = oncoanalyser_output_dir.resolve("${case_id}/purple/${sample_id_tumor}.purple.cnv.somatic.tsv")
        def cobalt_ratio_pcf_normal = sample_id_normal ? oncoanalyser_output_dir.resolve("${case_id}/cobalt/${sample_id_tumor}.cobalt.ratio.pcf") : ''
        def cobalt_ratio_pcf_tumor  = oncoanalyser_output_dir.resolve("${case_id}/cobalt/${sample_id_tumor}.cobalt.ratio.pcf")
        def snv_vcf_path    = oncoanalyser_output_dir.resolve("${case_id}/purple/${sample_id_tumor}.purple.somatic.vcf.gz")
        def snv_vcf_tbi_path = oncoanalyser_output_dir.resolve("${case_id}/purple/${sample_id_tumor}.purple.somatic.vcf.gz.tbi")
        def sv_vcf_path     = oncoanalyser_output_dir.resolve("${case_id}/purple/${sample_id_tumor}.purple.sv.vcf.gz")
        def sv_vcf_tbi_path = oncoanalyser_output_dir.resolve("${case_id}/purple/${sample_id_tumor}.purple.sv.vcf.gz.tbi")
        def linx_fusion_tsv_path = oncoanalyser_output_dir.resolve("${case_id}/linx/somatic_annotations/${sample_id_tumor}.linx.fusion.tsv")
        def linx_breakends_tsv_path = oncoanalyser_output_dir.resolve("${case_id}/linx/somatic_annotations/${sample_id_tumor}.linx.breakend.tsv")
        def linx_sv_tsv_path = oncoanalyser_output_dir.resolve("${case_id}/linx/somatic_annotations/${sample_id_tumor}.linx.svs.tsv")


    return [
            "case_id: $case_id",
            "sample_id_normal: $sample_id_normal",
            "sample_id_tumor: $sample_id_tumor",
            "sex: $sex",
            "amber_baf_tsv_gz: $amber_baf_tsv_gz",
            "bam_normal: $bam_normal_path",
            "bai_normal: $bai_normal_path",
            "bam_tumor: $bam_tumor_path",
            "bai_tumor: $bai_tumor_path",
            "cnv_gene_tsv: $cnv_gene_tsv",
            "cnv_segment_tsv: $cnv_segment_tsv",
            "cobalt_ratio_pcf_normal: $cobalt_ratio_pcf_normal",
            "cobalt_ratio_pcf_tumor: $cobalt_ratio_pcf_tumor",
            "snv_vcf: $snv_vcf_path",
            "snv_vcf_tbi: $snv_vcf_tbi_path",
            "sv_vcf: $sv_vcf_path",
            "sv_vcf_tbi: $sv_vcf_tbi_path",
            "linx_fusion_tsv: $linx_fusion_tsv_path",
            "linx_breakends_tsv: $linx_breakends_tsv_path",
            "linx_sv_tsv: $linx_sv_tsv_path"
        ]
    }
}
