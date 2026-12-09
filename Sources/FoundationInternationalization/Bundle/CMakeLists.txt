##===----------------------------------------------------------------------===##
##
## This source file is part of the Swift open source project
##
## Copyright (c) 2026 Apple Inc. and the Swift project authors
## Licensed under Apache License v2.0
##
## See LICENSE.txt for license information
## See CONTRIBUTORS.md for the list of Swift project authors
##
## SPDX-License-Identifier: Apache-2.0
##
##===----------------------------------------------------------------------===##

target_include_directories(FoundationInternationalization PRIVATE .)
target_sources(FoundationInternationalization PRIVATE
    Bundle.swift
    Bundle_Binary.swift
    Bundle_Cache.swift
    Bundle_Error.swift
    Bundle_FileSystemRepresentation.swift
    Bundle_FrameworkOnly.swift
    Bundle_InfoDictionaryStorage.swift
    Bundle_InfoPlist.swift
    Bundle_Inner.swift
    Bundle_Loading.swift
    Bundle_LocTable.swift
    Bundle_Locale.swift
    Bundle_NoncopyableHelpers.swift
    Bundle_ObjC.swift
    Bundle_PlatformLayout.swift
    Bundle_PlugIn.swift
    Bundle_ProductPlatform.swift
    Bundle_PropertyListFilter.swift
    Bundle_PropertyListParsing.swift
    Bundle_PropertyListValueSink.swift
    Bundle_Resources.swift
    Bundle_Resources_Entry.swift
    Bundle_Resources_Search.swift
    Bundle_SplitFileName.swift
    Bundle_StringsDict.swift
    Bundle_StringsDictParsing.swift
    Bundle_StringsDictValue.swift
    Bundle_Strings_Context.swift
    Bundle_Strings_Sources.swift
    Bundle_Type.swift
    Bundle_Utilities.swift
    Bundle_Version.swift)
