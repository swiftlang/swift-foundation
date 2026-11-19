##===----------------------------------------------------------------------===##
##
## This source file is part of the Swift open source project
##
## Copyright (c) 2024 Apple Inc. and the Swift project authors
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
    Locale+CanonicalizedIdentifier.swift
    Locale+Components_ICU.swift
    Locale+FallbackLocalizations.swift
    Locale+KeywordList.swift
    Locale_Bridge.swift
    Locale_CanonicalIdentifierTables.swift
    Locale_ICU.swift
    Locale_Impl.swift
    Locale_ObjC.swift)
