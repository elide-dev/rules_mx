load("@rules_java//java:defs.bzl", "java_library")
load("@rules_mx//mx:native_image.bzl", "mx_native_image_layer")

java_library(name = "base", srcs = ["Base.java"])
java_library(name = "middle", srcs = ["Middle.java"], deps = [":base"])

mx_native_image_layer(name = "libbase", classpath = [":base"], directives = ["package=base"])
mx_native_image_layer(name = "libmiddle", classpath = [":middle"], directives = ["package=middle"], layers = [":libbase"])
filegroup(name = "bundle", srcs = [":libmiddle"], output_group = "layer_bundle")
