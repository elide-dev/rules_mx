load("@rules_graalvm//graalvm:defs.bzl", "native_image_layer_import")
load("@rules_java//java:defs.bzl", "java_import", "java_test")
load("@rules_mx//mx:java.bzl", "elide_java_library")
load("@rules_mx//mx:native_image.bzl", "mx_native_image_executable")
load("@rules_python//python:py_test.bzl", "py_test")

java_import(name = "base", jars = ["libbase.jar"])
java_import(name = "middle", jars = ["libmiddle.jar"], deps = [":base"])
elide_java_library(name = "application", javac_opts = ["--release", "21"], unified_release = 21, srcs = ["Main.java"], deps = [":middle"])
java_test(
    name = "jvm_test",
    main_class = "app.Main",
    use_testrunner = False,
    runtime_deps = [":application"],
)
native_image_layer_import(
    name = "imported",
    src = "libmiddle.nil",
    classpath = [":base", ":middle"],
    embedded_libraries = select({
        "@platforms//os:macos": ["libbase.dylib"],
        "@platforms//os:windows": ["libbase.dll"],
        "//conditions:default": ["libbase.so"],
    }),
)
mx_native_image_executable(
    name = "app",
    main_class = "app.Main",
    classpath = [":application"],
    output = "layered",
    image_args = [],
    layers = [":imported"],
)
py_test(name = "layer_test", srcs = ["roundtrip_test.py"], main = "roundtrip_test.py", args = ["$(rootpaths :app)"], data = [":app"])
