/// Serial owner of a `SystemSampler`. All reads run off the caller's actor, one at a time.
public actor TelemetryActor {
    nonisolated public let chip: ChipInfo
    private let sampler: SystemSampler

    public init() {
        let sampler = SystemSampler()
        chip = sampler.chip
        self.sampler = sampler
    }

    public init(sampler: sending SystemSampler) {
        chip = sampler.chip
        self.sampler = sampler
    }

    public func prime(_ subsystems: TelemetrySubsystems = .deltaBased) {
        sampler.prime(subsystems)
    }

    public func sample(_ subsystems: TelemetrySubsystems) -> SystemSnapshot {
        sampler.sample(subsystems)
    }

    public func sampleFans() -> FanSample {
        sampler.sampleFans()
    }
}
