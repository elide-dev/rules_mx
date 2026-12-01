# GraalPy's Windows extension defines NTDDI_WINBLUE. Replace the legacy
# Windows 7 macro from Bazel's stock MSVC toolchain to expose the same APIs.
foreach(language IN ITEMS C CXX)
  string(REGEX REPLACE "(^| +)[/-]D_WIN32_WINNT=[^ ]+" ""
    CMAKE_${language}_FLAGS "${CMAKE_${language}_FLAGS}")
  string(APPEND CMAKE_${language}_FLAGS " /D_WIN32_WINNT=0x0603")
endforeach()
