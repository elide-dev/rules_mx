"""Fetch the decoder sources selected by ZstdDecoderProject in the Graal suite."""

def _zstd_sources_impl(ctx):
    pin = json.decode(ctx.read(ctx.attr._pin))
    ctx.download_and_extract(url = pin["urls"], integrity = pin["integrity"], strip_prefix = pin["strip_prefix"])
    ctx.file("BUILD.bazel", """
load("@rules_cc//cc:cc_library.bzl", "cc_library")

package(default_visibility = ["//visibility:public"])

filegroup(name = "sources", srcs = %s)
cc_library(name = "headers", hdrs = glob(["**/*.h"]), includes = %s)
""" % (repr(pin["sources"]), repr(pin["includes"])))

zstd_sources = repository_rule(
    implementation = _zstd_sources_impl,
    attrs = {"_pin": attr.label(default = "//graal:zstd.json")},
)
