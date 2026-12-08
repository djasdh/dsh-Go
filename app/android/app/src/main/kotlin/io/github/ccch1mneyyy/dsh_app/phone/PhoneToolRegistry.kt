package io.github.ccch1mneyyy.dsh_app.phone

/**
 * One fixed tool's model-facing definition: the only input to `tools/list`.
 *
 * [PhoneToolCatalog] owns the ordered list of these; [PhoneToolRegistry] binds handlers to the
 * very same spec objects, so a served schema and its executable implementation cannot drift.
 * Every field enters each model request, so nothing here may depend on permission or runtime state.
 */
class PhoneToolSpec(
    val name: String,
    val description: String,
    val properties: Map<String, Any?>,
    val required: List<String>,
    /**
     * Acts on a screen through a [PhoneDriver] (needs accessibility or the background display).
     * Local metadata only: it is never serialized into the MCP schema.
     */
    val screenTool: Boolean = false,
    /** False when another MCP layer owns the call (diagnostics), so PhoneCore binds no handler. */
    val coreExecuted: Boolean = true,
) {
    fun toJson(): Map<String, Any?> = linkedMapOf(
        "name" to name,
        "description" to description,
        "inputSchema" to linkedMapOf<String, Any?>("type" to "object", "properties" to properties).apply {
            if (required.isNotEmpty()) put("required", required)
            put("additionalProperties", false)
        },
    )
}

/** One tool's implementation; [PhoneCore] supplies it, never the catalog. */
internal fun interface PhoneToolHandler {
    fun invoke(call: PhoneToolCall): PhoneCore.Out
}

/** A spec plus its executable handler; null when another layer owns the call (diagnostics). */
internal class PhoneTool(val spec: PhoneToolSpec, val listed: Boolean, val handler: PhoneToolHandler?)

/**
 * Everything a handler needs from one [PhoneCore.execute] call. The prepared call is the effective
 * one (post-admission refresh), matching what the removed `when (name)` used.
 */
internal class PhoneToolCall(
    val name: String,
    val args: Args,
    val scope: SerialWorker.Scope,
    val owner: PhoneTasks.Owner,
    val prepared: PhoneCore.PreparedCall,
    val progress: ((PhoneCore.WorkerCheckpoint) -> Unit)? = null,
    val systemReceipt: ((PhoneCore.Out) -> Unit)? = null,
    val deadline: PhoneCore.DispatchDeadline,
    val deadlineElapsedMs: Long? = null,
)

/**
 * Name-keyed view of the fixed tool set: one entry per [PhoneToolCatalog] spec, so `tools/list`
 * and dispatch are the same registry. [listJson] never includes internal pseudo-tools.
 */
internal class PhoneToolRegistry private constructor(private val entries: List<PhoneTool>) {
    private val byName: Map<String, PhoneTool> = entries.associateBy { it.spec.name }

    init {
        require(byName.size == entries.size) { "duplicate phone tool name" }
    }

    /** The fixed schema served by MCP `tools/list`, in catalog order. */
    fun listJson(): List<Map<String, Any?>> = entries.filter { it.listed }.map { it.spec.toJson() }

    /** Null for an unknown or externally handled name; [PhoneCore.execute] keeps its original fallback. */
    fun dispatch(call: PhoneToolCall): PhoneCore.Out? = byName[call.name]?.handler?.invoke(call)

    companion object {
        /**
         * Binds [handlers] to the catalog. Construction fails if the table and the catalog differ,
         * so adding a tool without an implementation (or vice versa) breaks tests immediately.
         * [internalTools] are dispatchable but never listed.
         */
        fun bind(handlers: Map<String, PhoneToolHandler>,
                 internalTools: Map<String, PhoneToolHandler> = emptyMap()): PhoneToolRegistry {
            val names = PhoneToolCatalog.names.toSet()
            val coreNames = PhoneToolCatalog.tools.filter { it.coreExecuted }.map { it.name }.toSet()
            require(handlers.keys == coreNames) {
                "phone tool handlers must match the catalog: extra=${handlers.keys - coreNames} missing=${coreNames - handlers.keys}"
            }
            require(internalTools.keys.none { it in names }) { "internal phone tool shadows a catalog tool" }
            val listed = PhoneToolCatalog.tools.map { spec ->
                PhoneTool(spec, listed = true, handler = handlers[spec.name])
            }
            val internal = internalTools.map { (name, handler) ->
                PhoneTool(PhoneToolSpec(name, "", emptyMap(), emptyList()), listed = false, handler)
            }
            return PhoneToolRegistry(listed + internal)
        }
    }
}
