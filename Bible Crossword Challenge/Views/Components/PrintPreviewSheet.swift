//
//  PrintPreviewSheet.swift
//  Bible Crossword Challenge
//
//  Preview and export a printable PDF of a puzzle, pack, or Journey.
//  Regenerates off the main thread whenever Answer Key, Large Print, or paper
//  size changes, then hands off straight to AirPrint or the system Share Sheet
//  with a properly named `.pdf` file.
//

import SwiftUI
import PDFKit
import UIKit

struct PrintPreviewSheet: View {
    let document: PrintablePDF.Document

    @Environment(\.analytics) private var analytics
    @Environment(\.dismiss) private var dismiss

    @State private var options = PrintablePDF.Options()
    @State private var pdfData: Data?
    @State private var pageCount = 0
    @State private var isRendering = false
    @State private var shareFile: ExportedPDF?
    @State private var exportError: String?
    @State private var didLogOpen = false

    private struct ExportedPDF: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                previewArea
                Divider()
                controlsArea
            }
            .background(Theme.background)
            .navigationTitle(document.isBooklet ? "Print Booklet" : "Print Puzzle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                guard !didLogOpen else { return }
                didLogOpen = true
                analytics.log(.printableOpened(
                    kind: document.kind.rawValue,
                    id: document.id,
                    puzzleCount: document.puzzles.count
                ))
            }
            .task(id: options) {
                await renderPDF()
            }
            .sheet(item: $shareFile) { file in
                ShareSheet(items: [file.url]) { completed in
                    if completed {
                        logExport(method: "share")
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .alert(
                "Couldn't Export PDF",
                isPresented: Binding(
                    get: { exportError != nil },
                    set: { if !$0 { exportError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                if let exportError { Text(exportError) }
            }
        }
    }

    // MARK: - Preview

    private var previewArea: some View {
        ZStack(alignment: .bottomTrailing) {
            if let pdfData {
                PDFPreviewCanvas(data: pdfData)
                    .accessibilityLabel("Printable PDF preview, \(pageCount) \(pageCount == 1 ? "page" : "pages")")
            } else {
                VStack(spacing: Theme.Spacing.s) {
                    ProgressView()
                    Text("Preparing pages…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if pageCount > 0 {
                HStack(spacing: 6) {
                    if isRendering {
                        ProgressView()
                            .controlSize(.mini)
                    }
                    Text("^[\(pageCount) page](inflect: true)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(Theme.Spacing.m)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Controls & Actions

    private var controlsArea: some View {
        VStack(spacing: Theme.Spacing.m) {
            VStack(spacing: 0) {
                Toggle(isOn: $options.includeAnswerKey) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Include answer key")
                            .font(.subheadline.weight(.medium))
                        Text(document.isBooklet
                             ? "Grouped at the back for group leaders"
                             : "Filled grid and Scripture references on the last page")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, 10)

                Divider().padding(.leading, Theme.Spacing.m)

                Toggle(isOn: $options.largePrint) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Large print clues")
                            .font(.subheadline.weight(.medium))
                        Text("Bigger type for handouts and easy reading")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, 10)

                Divider().padding(.leading, Theme.Spacing.m)

                HStack {
                    Text("Paper size")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: Theme.Spacing.m)
                    Picker("Paper size", selection: $options.pageSize) {
                        ForEach(PrintablePDF.PageSize.allCases) { size in
                            Text(size.label).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 160)
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, 10)
            }
            .elevatedCard()

            HStack(spacing: Theme.Spacing.s) {
                Button {
                    sharePDF()
                } label: {
                    Label("Share PDF", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pillTonal)
                .disabled(pdfData == nil)

                Button {
                    printPDF()
                } label: {
                    Label("Print", systemImage: "printer.fill")
                }
                .buttonStyle(.pillProminent)
                .disabled(pdfData == nil || !UIPrintInteractionController.isPrintingAvailable)
            }
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Rendering & Export

    private func renderPDF() async {
        isRendering = true
        let doc = document
        let opts = options
        let rendered: (Data, Int) = await Task.detached(priority: .userInitiated) {
            let data = PrintablePDF.render(doc, options: opts)
            let count = PDFDocument(data: data)?.pageCount ?? 0
            return (data, count)
        }.value
        guard !Task.isCancelled else { return }
        pdfData = rendered.0
        pageCount = rendered.1
        isRendering = false
    }

    private func printPDF() {
        guard let pdfData, UIPrintInteractionController.isPrintingAvailable else { return }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .grayscale
        info.jobName = document.title
        controller.printInfo = info
        controller.printingItem = pdfData
        controller.present(animated: true) { _, completed, _ in
            if completed {
                Task { @MainActor in
                    logExport(method: "airprint")
                }
            }
        }
    }

    private func sharePDF() {
        guard let pdfData else { return }
        do {
            let url = try PrintablePDF.writeTemporaryFile(data: pdfData, filename: document.suggestedFilename)
            shareFile = ExportedPDF(url: url)
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func logExport(method: String) {
        analytics.log(.printableExported(
            kind: document.kind.rawValue,
            id: document.id,
            method: method,
            includeAnswerKey: options.includeAnswerKey,
            largePrint: options.largePrint
        ))
    }
}

// MARK: - PDFKit Canvas

private struct PDFPreviewCanvas: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.pageShadowsEnabled = true
        view.backgroundColor = .clear
        view.pageBreakMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        view.document = PDFDocument(data: data)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        // Avoid resetting scroll position if the exact same bytes are handed in.
        if context.coordinator.lastData != data {
            context.coordinator.lastData = data
            view.document = PDFDocument(data: data)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastData: Data?
    }
}
