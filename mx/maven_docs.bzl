"""Render release Javadoc for the package set declared by an mx distribution."""

load("@rules_elide//elide:defs.bzl", "elide_apidocs", "elide_jar")
load("//mx:graph.bzl", "mx_resource_layout")

def mx_maven_doc(name, distribution, packages, version, opts):
    if packages == None:
        # mx publishes an explicit notice for distributions declaring noMavenJavadoc.
        mx_resource_layout(name = name, literals = {"index.html": "<html><body>No Javadoc</body></html>"})
        return
    elide_apidocs(
        name = name + "_docs",
        deps = [distribution],
        java_runtime = "@rules_mx//tools:labs_runtime",
        doclet = Label("@elide_doclet//jar"),
        packages = packages,
        data = [Label("//graal/apidocs:renderer_runtime")],
        javadoc_opts = ["--js-runtime", "$(location @rules_mx//graal/apidocs:renderer_runtime)"] + opts,
        include_subpackages = False,
        version = version,
        module_name = distribution.split(":")[-1],
        # Match the production Maven renderer in ci/elide/apidocs.py.
        problems = "warning",
        offline_links = {"https://docs.oracle.com/en/java/javase/25/docs/api/": "@rules_mx//graal/apidocs:jdk/element-list"},
    )
    native.filegroup(name = name + "_site", srcs = [":" + name + "_docs"], output_group = "apidocs_site")
    elide_jar(name = name, srcs = [":" + name + "_site"])
