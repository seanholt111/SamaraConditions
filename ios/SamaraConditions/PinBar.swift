// PinBar.swift
//
// 6-pin quick-tap bar under the map (spec sections 2 row 6 and 6):
// `1 NW · 2 Town · 3 SE · 4 Car W · 5 Car M · 6 Car E`, each with a sequential kJ pip and a red
// `!` when the map's solid dump glyph shows for that pin. `.plain` = labels with neutral dots
// (History filter). Accessibility layout: 2×3 grid of 44 pt cells.

import SamaraCore
import SwiftUI

struct PinBar: View {
    let mode: BeachMapMode

    @EnvironmentObject var model: AppModel
    @Environment(\.layoutMetrics) var metrics

    private var states: [MapPinState] {
        MapPinStates.make(mode: mode, pins: model.pins)
    }

    private var rowHeight: CGFloat {
        mode.isWeek ? metrics.weekPinBarH : metrics.pinBarH
    }

    var body: some View {
        Group {
            if metrics.isAccessibility {
                grid
            } else {
                row
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pin-bar")
    }

    // MARK: One row (iPhone 17 and SE)

    private var row: some View {
        let height = rowHeight
        // P1 fix: on SE each pill's hit area is padded invisibly to 44 pt tall.
        let pad: CGFloat = metrics.isCompact ? max(0, (44 - height) / 2) : 0
        return HStack(spacing: 3) {
            ForEach(states) { state in
                pill(state, height: height, hitPad: pad)
            }
        }
        .frame(height: height)
    }

    // MARK: 2×3 grid (accessibility sizes)

    private var grid: some View {
        let list = states
        let top = Array(list.prefix(3))
        let bottom = Array(list.dropFirst(3))
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(top) { state in
                    pill(state, height: 44, hitPad: 0)
                }
            }
            HStack(spacing: 4) {
                ForEach(bottom) { state in
                    pill(state, height: 44, hitPad: 0)
                }
            }
        }
    }

    private func pill(_ state: MapPinState, height: CGFloat, hitPad: CGFloat) -> some View {
        PinBarPill(
            state: state,
            isSelected: state.id == model.selectedPinID,
            height: height,
            fontSize: metrics.pillFont,
            hitPad: hitPad,
            onSelect: { id in model.selectedPinID = id }
        )
    }
}

private struct PinBarPill: View {
    let state: MapPinState
    let isSelected: Bool
    let height: CGFloat
    let fontSize: CGFloat
    /// Invisible vertical padding on each side so the hit area (and the accessibility frame)
    /// reaches 44 pt without changing the visible layout.
    let hitPad: CGFloat
    let onSelect: (Int) -> Void

    private static let idleText = Color(hex: 0x8FA4B6)

    private var pipColor: Color {
        state.isPlain ? Palette.muted : Palette.kjSequential(state.kj)
    }

    private var pipSize: CGFloat { max(5, fontSize * 0.55) }

    var body: some View {
        Button {
            onSelect(state.id)
        } label: {
            face
                .padding(.vertical, hitPad)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.spoken)
        .accessibilityIdentifier("pin-\(state.id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .padding(.vertical, -hitPad)
    }

    private var face: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(pipColor)
                .frame(width: pipSize, height: pipSize)
            Text(state.barLabel)
                .font(SamaraFont.num(fontSize, isSelected ? .bold : .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if state.glyph == .solid {
                Text("!")
                    .font(.system(size: fontSize, weight: .heavy))
                    .foregroundStyle(Palette.breakerDump)
            }
        }
        .foregroundStyle(isSelected ? Palette.cream : PinBarPill.idleText)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Palette.activeFill : Palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isSelected ? Palette.cream : Palette.border, lineWidth: 1)
        )
    }
}
