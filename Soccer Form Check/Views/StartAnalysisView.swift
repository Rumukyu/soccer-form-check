import SwiftUI
import AVKit
import SwiftData

struct StartAnalysisView: View {
    @State private var viewModel: StartAnalysisViewModel
    
    init(videoURL: URL, onSave: @escaping () -> Void = {}) {
        _viewModel = State(initialValue: StartAnalysisViewModel(videoURL: videoURL, onSave: onSave))
    }
    
    var body: some View {
        NavigationStack{
            ZStack {
                Color.appBackground.ignoresSafeArea()
                VStack {
                    
                    
                    Text("コンディション")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.appText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.top, 40)
                    
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach([ConditionType.excellent, .good, .normal, .tired], id: \.self) { condition in
                                conditionButton(condition)
                            }
                            Spacer()
                        }
                        HStack(spacing: 8) {
                            conditionButton(.pain)
                            Spacer()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 10)
                    
                    Text(viewModel.selectedCondition.map { "コンディション: \($0.rawValue)" } ?? "コンディションを選んでください")
                        .font(.subheadline)
                        .foregroundStyle(viewModel.selectedCondition != nil ? Color.appPrimary : Color.appTextSecondary)
                        .padding(.bottom, 20)
                    Text("分析する項目")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.appText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                    
                    Picker("スキルタイプ", selection: Binding(
                        get: { viewModel.selectedSkill ?? .shoot },
                        set: { viewModel.selectedSkill = $0 }
                    )) {
                        ForEach(SkillType.allCases, id: \.self) { skill in
                            Text(skill.rawValue).tag(skill)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Color.appPrimary)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(Color.appText)
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                    
                    Text("フリーメモ")
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .font(.title2)
                    
                    TextField("練習内容を細かく書くことでAIの質が上がります（ロングシュート、ロングパスなど）", text: $viewModel.freeMemo, axis: .vertical)
                        .lineLimit(3, reservesSpace: true)
                        .padding()
                        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(Color.appText)
                        .padding(.horizontal)
                    
                    if viewModel.isLoading {
                        VStack(spacing: 12) {
                            ProgressView()
                                .scaleEffect(1.2)
                            Text(viewModel.loadingMessage)
                                .font(.subheadline)
                                .foregroundStyle(Color.appTextSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.vertical, 20)
                    } else {
                        Button {
                            viewModel.startAnalysis()
                        } label: {
                            Text("分析を開始")
                                .font(.title)
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                                .frame(maxWidth: 250)
                                .padding(.vertical, 14)
                                .background(
                                    viewModel.selectedCondition == nil ? Color.appPrimary.opacity(0.4) : Color.appPrimary,
                                    in: RoundedRectangle(cornerRadius: 20)
                                )
                        }
                        .disabled(viewModel.selectedCondition == nil)
                    }
                    Spacer()
                }
            }
            .onAppear {
                viewModel.setupServices()
            }
            .alert("エラー", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button("OK") { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .navigationDestination(isPresented: $viewModel.isAnalysisStarted) {
                if let data = viewModel.analysisData {
                    AnalysisResults(soccerData: data, onSave: viewModel.onSave)
                }
            }
        }
    }
    
    private func conditionButton(_ condition: ConditionType) -> some View {
        Button(condition.rawValue) {
            viewModel.selectedCondition = condition
        }
        .fontWeight(.heavy)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(viewModel.selectedCondition == condition ? Color.appPrimary : Color.appPrimary.opacity(0.3), in: RoundedRectangle(cornerRadius: 40))
        .foregroundStyle(.white)
    }
}

#Preview {
    StartAnalysisView(videoURL: URL(string: "https://www.w3schools.com/html/mov_bbb.mp4")!)
        .modelContainer(previewContainer)
}
