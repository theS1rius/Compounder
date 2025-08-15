module compounder::staking {
    use sui::balance::{Self, Balance};
    use sui::clock::{Self, Clock};
    use sui::coin::{Self, Coin};
    use sui::event;
    use sui::object::{Self, UID};
    use sui::tx_context::{Self, TxContext};

    /// Events
    struct StakeEvent has copy, drop {
        user: address,
        amount: u64,
        lock_until: u64,
    }

    struct UnstakeEvent has copy, drop {
        user: address,
        principal: u64,
        reward: u64,
    }

    struct ClaimEvent has copy, drop {
        user: address,
        reward: u64,
    }

    /// Pool configuration
    struct Config has copy, drop, store {
        /// basis points per second (1e4 = 100%)
        reward_rate_bps_per_s: u64,
        /// early claim/unstake penalty in bps applied to rewards (not principal)
        early_penalty_bps: u64,
        /// minimal lock duration in seconds
        min_lock_s: u64,
    }

    /// Admin owned pool object
    struct Pool<phantom T> has key {
        id: UID,
        admin: address,
        cfg: Config,
        /// reward reserve in the same coin type as staked token
        rewards: Balance<T>,
        /// vault holding all staked principal
        vault: Balance<T>,
        /// total currently staked (for reference/metrics)
        total_staked: u64,
    }

    /// Per-user stake position NFT
    struct Position<phantom T> has key {
        id: UID,
        owner: address,
        amount: u64,
        start_ts: u64,
        lock_until: u64,
        claimed_reward: u64,
    }

    /// Create a new pool. Admin funds rewards by depositing Coin<T>.
    public fun create_pool<T>(
        cfg: Config,
        ctx: &mut TxContext,
    ): Pool<T> {
        Pool<T> {
            id: object::new(ctx),
            admin: tx_context::sender(ctx),
            cfg,
            rewards: balance::zero<T>(),
            vault: balance::zero<T>(),
            total_staked: 0,
        }
    }

    /// Deposit rewards reserve
    public fun deposit_rewards<T>(pool: &mut Pool<T>, coins: Coin<T>) {
        let amount = coin::value(&coins);
        balance::join(&mut pool.rewards, coin::into_balance(coins));
        event::emit(ClaimEvent{ user: pool.admin, reward: amount });
    }

    /// Withdraw unneeded rewards to admin
    public fun withdraw_rewards<T>(pool: &mut Pool<T>, amount: u64, ctx: &mut TxContext): Coin<T> {
        assert!(tx_context::sender(ctx) == pool.admin, 0);
        let b = balance::split(&mut pool.rewards, amount);
        coin::from_balance(b)
    }

    /// Stake coins to receive a position locked for at least cfg.min_lock_s
    public fun stake<T>(
        pool: &mut Pool<T>,
        coins: Coin<T>,
        lock_s: u64,
        clock: &Clock,
        ctx: &mut TxContext
    ): Position<T> {
        let amount = coin::value(&coins);
        assert!(amount > 0, 1);
        balance::join(&mut pool.vault, coin::into_balance(coins));
        pool.total_staked = pool.total_staked + amount;

        let now = timestamp_s(clock);
        let min_lock = pool.cfg.min_lock_s;
        let lock_until = now + if (lock_s < min_lock) { min_lock } else { lock_s };

        let sender = tx_context::sender(ctx);
        event::emit(StakeEvent{ user: sender, amount, lock_until });
        Position<T> {
            id: object::new(ctx),
            owner: sender,
            amount,
            start_ts: now,
            lock_until,
            claimed_reward: 0,
        }
    }

    /// View: pending reward (without penalty)
    public fun pending_reward<T>(pool: &Pool<T>, pos: &Position<T>, clock: &Clock): u64 {
        let now = timestamp_s(clock);
        let elapsed = if (now > pos.start_ts) { now - pos.start_ts } else { 0 };
        let total = pos.amount * pool.cfg.reward_rate_bps_per_s * elapsed / 10000;
        if (total > pos.claimed_reward) { total - pos.claimed_reward } else { 0 }
    }

    /// Claim rewards into a Coin<T>
    public fun claim<T>(pool: &mut Pool<T>, pos: &mut Position<T>, clock: &Clock, ctx: &mut TxContext): Coin<T> {
        // Only owner can claim
        assert!(pos.owner == tx_context::sender(ctx), 4);
        let mut reward = pending_reward(pool, pos, clock);
        let now = timestamp_s(clock);
        if (now < pos.lock_until) {
            let penalty = reward * pool.cfg.early_penalty_bps / 10000;
            reward = reward - penalty;
        };
        pos.claimed_reward = pos.claimed_reward + reward;
        let b = balance::split(&mut pool.rewards, reward);
        coin::from_balance(b)
    }

    /// Unstake returns principal plus any remaining reward (penalized if early) in a single Coin<T>
    public fun unstake<T>(pool: &mut Pool<T>, pos: Position<T>, clock: &Clock, ctx: &mut TxContext): Coin<T> {
        // Copy out fields we need before moving `pos`
        let owner = pos.owner;
        let amount = pos.amount;
        let lock_until = pos.lock_until;
        let start_ts = pos.start_ts;
        let claimed = pos.claimed_reward;
        // Ownership check
        assert!(owner == tx_context::sender(ctx), 2);

        let now = timestamp_s(clock);
        let elapsed = if (now > start_ts) { now - start_ts } else { 0 };
        let mut reward = amount * pool.cfg.reward_rate_bps_per_s * elapsed / 10000;
        if (reward > claimed) { reward = reward - claimed } else { reward = 0 };
        if (now < lock_until) {
            let penalty = reward * pool.cfg.early_penalty_bps / 10000;
            reward = reward - penalty;
        };

        pool.total_staked = pool.total_staked - amount;
        // Now move `pos` and delete the UID
        let Position { id, owner: _, amount: _, start_ts: _, lock_until: _, claimed_reward: _, } = pos;
        object::delete(id);

        // Split principal from vault and reward from rewards reserve, then merge and return
        let principal_b = balance::split(&mut pool.vault, amount);
        let mut coin_out = coin::from_balance(principal_b);
        let reward_b = balance::split(&mut pool.rewards, reward);
        let reward_coin = coin::from_balance(reward_b);
        coin::join(&mut coin_out, reward_coin);
        event::emit(UnstakeEvent{ user: owner, principal: amount, reward });
        coin_out
    }

    /// Update pool config
    public fun set_config<T>(pool: &mut Pool<T>, cfg: Config, ctx: &mut TxContext) {
        assert!(tx_context::sender(ctx) == pool.admin, 3);
        pool.cfg = cfg;
    }

    fun timestamp_s(clock: &Clock): u64 { clock::timestamp_ms(clock) / 1000 }
}
