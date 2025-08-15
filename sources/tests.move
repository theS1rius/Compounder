module compounder::tests {
    use sui::clock::Clock;
    use sui::test_scenario as ts;
    use sui::sui::SUI;

    use super::staking;

    #[test]
    public fun basic_flow() {
        let scenario = ts::begin();
        let admin = ts::next_account(&mut scenario);
        let user = ts::next_account(&mut scenario);
        ts::set_active(admin);

    let cfg = staking::Config{ reward_rate_bps_per_s: 100, early_penalty_bps: 500, min_lock_s: 60 };
    let mut pool = staking::create_pool<SUI>(cfg, &mut ts::ctx(&mut scenario));

        // fund rewards with 1_000_000_000 MIST
    let reward = ts::mint_sui(admin, 1_000_000_000);
    staking::deposit_rewards<SUI>(&mut pool, reward);

        // user stakes 100_000_000 MIST
        ts::set_active(user);
    let stake_coin = ts::mint_sui(user, 100_000_000);
        let clock = ts::create_clock(&mut scenario);
    let mut pos = staking::stake<SUI>(&mut pool, stake_coin, 120, &clock, &mut ts::ctx(&mut scenario));

        // advance time by 120s
        ts::warp_seconds(&clock, 120);
    let _reward_coin = staking::claim<SUI>(&mut pool, &mut pos, &clock, &mut ts::ctx(&mut scenario));

        // unstake after lock
    let _out = staking::unstake<SUI>(&mut pool, pos, &clock, &mut ts::ctx(&mut scenario));
        ts::end(scenario);
    }
}
