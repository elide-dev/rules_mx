"""Run mx benchmark against a Bazel-built JMH suite and its runtime dependencies."""

load("@rules_java//java:java_binary.bzl", "java_binary")
load("@rules_python//python:py_binary.bzl", "py_binary")

def mx_jmh_benchmark(name, runtime_deps, benchmark, jmh_args = [], visibility = None):
    """Expose a runnable mx JMH suite. Additional JMH arguments follow bazel run's --."""
    binary = name + "_runner"
    java_binary(
        name = binary,
        main_class = "org.openjdk.jmh.Main",
        runtime_deps = runtime_deps,
        tags = ["manual"],
        testonly = True,
    )
    jar = ":" + binary + "_deploy.jar"
    mx = str(Label("@graal_mx//:mx_cli"))
    src = Label("//mx:run_benchmark.py")
    py_binary(
        name = name,
        srcs = [src],
        main = src,
        deps = ["@rules_python//python/runfiles"],
        args = [
            "$(rlocationpath " + mx + ")",
            "$(rlocationpath " + jar + ")",
            name,
            benchmark,
        ] + jmh_args,
        data = [mx, jar],
        testonly = True,
        tags = ["manual"],
        visibility = visibility,
    )
