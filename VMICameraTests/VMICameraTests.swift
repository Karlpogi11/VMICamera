//
//  VMICameraTests.swift
//  VMICameraTests
//
//  Created by Karl Garcia on 5/9/26.
//

import Testing
import Foundation
@testable import VMICamera

struct VMICameraTests {

    @Test func newCapturePathUsesMainCategoryDateAndARFolders() {
        let session = VMISession()
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.year = 2026
        components.month = 9
        components.day = 15
        let date = components.date!

        #expect(session.folderPathComponents(
            mainFolder: "PMG",
            category: "KBB",
            date: date,
            arNumber: "20012345"
        ) == ["PMG", "KBB", "2026-09-15", "20012345"])
    }

    @Test func missingCategoryUsesUncategorizedFolder() {
        let session = VMISession()
        #expect(session.folderPathComponents(
            mainFolder: "PMG",
            category: nil,
            date: Date(timeIntervalSince1970: 0),
            arNumber: "200/12345"
        )[1] == "Uncategorized")
    }

    @Test func folderComponentsSanitizePathSeparators() {
        let session = VMISession()
        #expect(session.folderPathComponents(
            mainFolder: "PM/G",
            category: "KBB",
            date: Date(timeIntervalSince1970: 0),
            arNumber: "200/12345"
        ).first == "PM-G")
    }

    @Test func labeledCaptureUsesOneDistinctFolderName() {
        let session = VMISession()

        #expect(session.captureFolderName(
            reference: "200/12345",
            label: "DOA / documents"
        ) == "200-12345 — DOA - documents")
    }

    @Test func labeledCapturePathKeepsDateAndCategoryLevels() {
        let session = VMISession()
        let components = session.folderPathComponents(
            mainFolder: "PMG",
            category: "KBB",
            date: Date(timeIntervalSince1970: 0),
            arNumber: "20012345",
            label: "Part 2"
        )

        #expect(components == ["PMG", "KBB", "1970-01-01", "20012345 — Part 2"])
    }

    @Test func suggestedRenamePrefixesCategoryAndDate() {
        let session = VMISession()
        let folder = LibrarySubfolder(
            mainFolderName: "PMG",
            name: "20012345",
            folderURL: URL(fileURLWithPath: "/tmp/PMG/SK/2026-09-15/20012345"),
            fileCount: 3,
            createdAt: Date(),
            category: "SK",
            isDone: false,
            isUploaded: false,
            relativePath: "SK/2026-09-15/20012345"
        )

        #expect(session.suggestedRename(for: folder) == "SK 2026-09-15")
    }

    @Test func suggestedRenameKeepsNameWhenUncategorized() {
        let session = VMISession()
        let folder = LibrarySubfolder(
            mainFolderName: "PMG",
            name: "20012345",
            folderURL: URL(fileURLWithPath: "/tmp/PMG/Uncategorized/2026-09-15/20012345"),
            fileCount: 3,
            createdAt: Date(),
            category: nil,
            isDone: false,
            isUploaded: false,
            relativePath: "Uncategorized/2026-09-15/20012345"
        )

        #expect(session.suggestedRename(for: folder) == "20012345")
    }

}
