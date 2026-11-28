import CoreML
import LiveScopeCore
import LiveScopeEngine
import Testing

@Suite(.enabled(if: TestArtifacts.isPresent, TestArtifacts.skipReason))
struct ModelContractTests {
    @Test func `stub set loads, validates and agrees with the catalog`() async throws {
        let models = try await TestArtifacts.modelSet()
        #expect(models.contract.layout.groupSizes == [512, 2048, 8192])
        #expect(models.contract.layout == SlotLayout(groupSizes: models.catalog.groups, slotsPerGroup: models.catalog.slots))
        #expect(models.contract.grid.inputSize == 224 || models.contract.grid.inputSize == 196)
        #expect(models.catalog.saeID == models.contract.saeID)
        #expect(models.catalog.thumbTiers.shown >= models.catalog.thumbTiers.other)
    }

    @Test func `installed catalog follows every bundle rule`() async throws {
        let problems = try await TestArtifacts.modelSet().catalogBundle.problems()
        #expect(problems.isEmpty, "\(problems.count) problems, first: \(problems.prefix(5))")
    }
}

@Test func `compute units are fixed per role`() {
    #expect(ModelComputeUnits.units(for: .encoder) == .cpuAndNeuralEngine)
    #expect(ModelComputeUnits.units(for: .topk) == .cpuOnly)
    #expect(ModelComputeUnits.units(for: .tail) == .cpuAndNeuralEngine)
}
