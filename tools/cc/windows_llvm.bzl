"""Extract the Windows symbol tools from the LLVM archive pinned by the mx SDK."""

def _tools(ctx):
    ctx.actions.run(
        executable = ctx.executable._extract,
        inputs = [ctx.file.archive],
        outputs = [ctx.outputs.nm, ctx.outputs.objdump],
        arguments = [ctx.file.archive.path, ctx.outputs.nm.path, ctx.outputs.objdump.path],
        mnemonic = "MxWindowsLLVMTools",
    )

windows_llvm_tools = rule(
    implementation = _tools,
    attrs = {
        "archive": attr.label(allow_single_file = True, mandatory = True),
        "nm": attr.output(mandatory = True),
        "objdump": attr.output(mandatory = True),
        "_extract": attr.label(default = Label("//tools/cc:extract_windows_tools"), executable = True, cfg = "exec"),
    },
)
