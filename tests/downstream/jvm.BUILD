load("@rules_java//java:defs.bzl", "java_test")

java_test(
    name = "jvm_test",
    main_class = "app.Main",
    use_testrunner = False,
    runtime_deps = ["//:application"],
)
