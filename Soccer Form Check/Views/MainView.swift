import SwiftUI
import SwiftData

struct MainView: View {

    @Environment(\.modelContext) var context
    @Query var soccerDataList: [SoccerData]
    @State private var showVideoPicker = false

    var body: some View {
        NavigationStack {
        ZStack {
            Color.gray.opacity(0.15)
                .ignoresSafeArea()
            ScrollView {
                VStack {
                    Text("Form Check")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .padding()
                    Text("練習を分析してフィードバックを受けよう")
                        .padding(.bottom, 10)
                    Button {
                        showVideoPicker = true
                    } label: {
                        Text("分析を開始")
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                            .frame(maxWidth:250)
                    }
                    .padding(25)
                    .background(Color.blue.opacity(0.85), in: RoundedRectangle(cornerRadius: 20))
                    .padding(.horizontal)
                    Text("最近の分析")
                        .font(.title2)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.top, 20)
                    if soccerDataList.isEmpty {
                        Text("データがありません")
                            .font(.body)
                            .fontWeight(.bold)
                            .padding(.top, 20)
                    } else {
                        ForEach(soccerDataList) { soccerData in
                            NavigationLink(destination: DetailView(soccerData: soccerData)) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(soccerData.title)
                                            .font(.headline)
                                            .fontWeight(.bold)
                                            .foregroundStyle(.black)
                                        Text(soccerData.date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        HStack {
                                            TagView(
                                                label: soccerData.footScore >= 70 ? "軸足◎" : "軸足△",
                                                color: soccerData.footScore >= 70 ? .green : .orange
                                            )
                                            TagView(
                                                label: soccerData.timingScore >= 70 ? "タイミング◎" : "タイミング△",
                                                color: soccerData.timingScore >= 70 ? .green : .orange
                                            )
                                        }

                                    }
                                    Spacer()
                                    Text("\(soccerData.totalScore)")
                                        .font(.title)
                                        .fontWeight(.bold)
                                        .foregroundStyle(soccerData.totalScore >= 70 ? .blue : .yellow)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding()
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal)
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        } // NavigationStack
        .sheet(isPresented: $showVideoPicker) {
            VideoPickerView(onSave: { showVideoPicker = false })
        }
    }
}

#Preview {
    MainView()
        .modelContainer(previewContainer)
}
