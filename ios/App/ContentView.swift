//
//  ContentView.swift
//  PCMxMaxGod
//
//  Layout copied from the FluxOS screen:
//
//      [ green banner: Điểm truy cập cá nhân · 1 Kết nối ]
//      [ PCMxMaxGod                          ]
//      [                                     ]
//      [   PCMxMaxGod       (large title)     ]
//      [   Truyền hình ảnh & âm thanh …      ]
//      [                                     ]
//      [        ( ● )      big disc          ]
//      [                                     ]
//      [   Bấm nút tròn ở trên để Bắt đầu …  ]
//      [                                     ]
//      [  ┌ Hướng dẫn kết nối với PC ─────┐   ]
//      [  │ 1. Cắm cáp USB …              │   ]
//      [  │ 2. Mở PCMxMaxGod trên PC …    │   ]
//      [  │ 3. Bấm nút tròn …             │   ]
//      [  └───────────────────────────────┘   ]
//
//  Same structure, same wording, same order. The only change is the address
//  of the PC: FluxOS uses USB so it needs no address; this build streams over
//  WiFi and finds the PC with a broadcast beacon, falling back to a typed
//  address when the router blocks broadcast.
//

import SwiftUI
import ReplayKit

struct ContentView: View {
    @AppStorage("pcHost") private var host: String = ""
    @AppStorage("pcPort") private var port: Int = 9911
    @AppStorage("bitrate") private var bitrate: Int = 8_000_000
    @AppStorage("fps") private var fps: Int = 60
    @AppStorage("audioEnabled") private var audioEnabled: Bool = true

    @State private var status: String = "Đang tìm PC…"
    @State private var statusKind: StatusKind = .idle
    @State private var editing: Bool = false
    @State private var discovered: String = ""
    @State private var searching: Bool = true
    @State private var broadcasting: Bool = false

    private let appGroup = "group.com.pcmxmaxgod.cast"
    private let extensionId = "com.pcmxmaxgod.cast.BroadcastExtension"

    enum StatusKind {
        case idle, ok, warn, bad

        var color: Color {
            switch self {
            case .idle: return Color(red: 0.58, green: 0.64, blue: 0.72)
            case .ok:   return Color(red: 0.65, green: 0.95, blue: 0.82)
            case .warn: return Color(red: 0.99, green: 0.85, blue: 0.45)
            case .bad:  return Color(red: 0.97, green: 0.44, blue: 0.44)
            }
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                accessBanner

                Text("PCMxMaxGod")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 44)

                        Text("PCMxMaxGod")
                            .font(.system(size: 40, weight: .bold))
                            .foregroundColor(.white)

                        Text("Truyền hình ảnh & âm thanh mượt mà qua WiFi")
                            .font(.system(size: 13))
                            .foregroundColor(Color(white: 0.62))
                            .multilineTextAlignment(.center)
                            .padding(.top, 10)
                            .padding(.horizontal, 24)

                        Spacer(minLength: 34)

                        broadcastDisc

                        Text(broadcasting
                             ? "Bấm nút tròn ở trên để Dừng truyền phát"
                             : "Bấm nút tròn ở trên để Bắt đầu / Dừng truyền phát")
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.62))
                            .multilineTextAlignment(.center)
                            .padding(.top, 22)
                            .padding(.horizontal, 30)

                        statusLine
                            .padding(.top, 8)

                        instructions
                            .padding(.top, 26)
                            .padding(.horizontal, 16)

                        targetRow
                            .padding(.top, 14)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 30)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: onAppear)
        .onDisappear { Discovery.shared.stop() }
        .sheet(isPresented: $editing) {
            SettingsSheet(host: $host, port: $port,
                          bitrate: $bitrate, fps: $fps,
                          audioEnabled: $audioEnabled,
                          onSave: {
                              syncConfig()
                              editing = false
                          })
        }
    }

    // ------------------------------------------------------------------ view

    /// The green strip at the very top of the FluxOS screen.
    private var accessBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "personalhotspot")
                .font(.system(size: 11))
            Text(host.isEmpty
                 ? "Đang tìm điểm truy cập"
                 : "Điểm truy cập cá nhân · 1 Kết nối")
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundColor(.black)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color(red: 0.29, green: 0.87, blue: 0.50))
    }

    /// The dark disc with the white record dot, exactly as FluxOS draws it.
    private var broadcastDisc: some View {
        BroadcastDiscButton(
            preferredExtension: extensionId,
            showsMicrophone: audioEnabled,
            isActive: broadcasting
        ) { opened in
            if host.isEmpty {
                status = "Chưa tìm thấy PC — nhập địa chỉ bằng tay"
                statusKind = .warn
                editing = true
                return
            }

            syncConfig()

            if opened {
                broadcasting = true
                status = "Chọn «PCMxMaxGod» rồi bấm Bắt đầu"
                statusKind = .ok
            } else {
                status = "Mở Control Center → Ghi màn hình → PCMxMaxGod"
                statusKind = .warn
            }
        }
    }

    private var statusLine: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusKind.color)
                .frame(width: 6, height: 6)
            Text(status)
                .font(.system(size: 11))
                .foregroundColor(statusKind.color)
        }
    }

    /// The "Hướng dẫn kết nối với PC" card, worded like the original.
    private var instructions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hướng dẫn kết nối với PC")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)

            VStack(alignment: .leading, spacing: 8) {
                step("1.", "Cắm cáp USB kết nối iPhone với máy tính,",
                     detail: "hoặc để chung một mạng WiFi.")
                step("2.", "Mở PCMxMaxGod trên PC, chọn nguồn «AirPlay»",
                     detail: "rồi bấm «Kết nối».")
                step("3.", "Bấm nút tròn phía trên (hoặc giữ nút Ghi màn hình ở",
                     detail: "Control Center) và chọn «PCMxMaxGod».")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(red: 0.11, green: 0.11, blue: 0.12))
        .cornerRadius(12)
    }

    private func step(_ number: String, _ text: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(number)
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.62))
                .frame(width: 16, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(text)
                    .font(.system(size: 13))
                    .foregroundColor(Color(white: 0.78))
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundColor(Color(white: 0.78))
            }
        }
    }

    /// Where the stream goes — tap to change.
    private var targetRow: some View {
        HStack {
            Image(systemName: "wifi")
                .font(.system(size: 12))
                .foregroundColor(Color(white: 0.5))
            Text(host.isEmpty ? "chưa có PC" : "\(host):\(port)")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(Color(white: 0.7))
            Spacer()
            Text("\(fps) fps · \(bitrate / 1_000_000) Mbps")
                .font(.system(size: 11))
                .foregroundColor(Color(white: 0.45))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(red: 0.11, green: 0.11, blue: 0.12))
        .cornerRadius(10)
        .onTapGesture { editing = true }
    }

    // ---------------------------------------------------------------- logic

    private func onAppear() {
        Compat.applyDarkAppearance()

        if host.isEmpty {
            startDiscovery()
        } else {
            searching = false
            status = "Sẵn sàng — \(host):\(port)"
            statusKind = .idle
            syncConfig()
        }
    }

    private func startDiscovery() {
        searching = true
        status = "Đang tìm PC trên mạng…"
        statusKind = .idle

        Discovery.shared.start { found in
            guard host.isEmpty else { return }
            host = found.host
            port = found.port
            discovered = found.name
            searching = false
            status = "Đã tìm thấy \(found.name)"
            statusKind = .ok
            syncConfig()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            if searching {
                searching = false
                status = "Không thấy PC — chạm dòng dưới để nhập tay"
                statusKind = .warn
            }
        }
    }

    private func syncConfig() {
        guard let defaults = UserDefaults(suiteName: appGroup) else { return }
        defaults.set([
            "host": host,
            "port": port,
            "bitrate": bitrate,
            "fps": fps,
            "audio": audioEnabled,
        ], forKey: "pcmx.cast.config")
        defaults.synchronize()
    }
}

// ---------------------------------------------------------------------------

struct SettingsSheet: View {
    @Binding var host: String
    @Binding var port: Int
    @Binding var bitrate: Int
    @Binding var fps: Int
    @Binding var audioEnabled: Bool
    var onSave: () -> Void

    @State private var hostDraft: String = ""
    @State private var portDraft: String = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("PC")) {
                    TextField("192.168.1.2", text: $hostDraft)
                        .keyboardType(.numbersAndPunctuation)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("9911", text: $portDraft)
                        .keyboardType(.numberPad)
                }

                Section(header: Text("Chất lượng")) {
                    Picker("FPS", selection: $fps) {
                        Text("30").tag(30)
                        Text("60").tag(60)
                    }
                    Picker("Bitrate", selection: $bitrate) {
                        Text("4 Mbps").tag(4_000_000)
                        Text("8 Mbps").tag(8_000_000)
                        Text("12 Mbps").tag(12_000_000)
                        Text("20 Mbps").tag(20_000_000)
                    }
                    Toggle("Âm thanh", isOn: $audioEnabled)
                }

                Section(header: Text("Ghi chú")) {
                    Text("Điện thoại và PC phải cùng một mạng WiFi. "
                         + "Trên PC mở cổng \(portDraft) trong firewall.")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Cấu hình")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        host = hostDraft.trimmingCharacters(in: .whitespaces)
                        port = Int(portDraft) ?? 9911
                        onSave()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { onSave() }
                }
            }
            .onAppear {
                hostDraft = host
                portDraft = String(port)
            }
        }
    }
}
