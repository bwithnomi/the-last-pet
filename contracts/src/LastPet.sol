// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title The Last Pet
/// @notice One creature, shared by the whole internet. Feed it or poison it.
///         If nobody feeds it for 24 hours it dies, and this contract locks forever,
///         leaving a gravestone that names the wallet that fed it last.
/// @dev There is no owner, no admin, no upgrade path and no way to revive it. On purpose.
contract LastPet {
    // ─── Rules ──────────────────────────────────────────────────────────────
    uint256 public constant STARVE_AFTER = 24 hours; // a feed resets the clock to this
    uint256 public constant POISON_DAMAGE = 1 hours; // each poison takes this off the clock
    uint256 public constant COOLDOWN = 5 minutes; // per wallet, for feeding and poisoning
    uint256 public constant BOARD_SIZE = 10;

    enum Cause {
        None,
        Starved,
        Poisoned
    }

    struct Entry {
        address who;
        uint32 count;
    }

    struct Gravestone {
        uint64 diedAt;
        uint64 lifespan; // seconds alive
        address lastFeeder;
        address killer; // the poisoner who landed the last dose, or zero if it starved
        Cause cause;
        uint32 feeds;
        uint32 poisons;
        uint32 uniqueFeeders;
    }

    // ─── State ──────────────────────────────────────────────────────────────
    string public name;
    uint64 public immutable bornAt;
    uint64 public deadline; // the moment it starves unless someone feeds it
    uint64 public closestCall = type(uint64).max; // fewest seconds left it ever had when fed

    uint32 public feedCount;
    uint32 public poisonCount;
    uint32 public uniqueFeeders;
    uint32 public uniquePoisoners;
    address public lastFeeder;

    bool public buried;
    Gravestone internal _grave;

    mapping(address => uint32) public feedsBy;
    mapping(address => uint32) public poisonsBy;
    mapping(address => uint64) public lastActionAt;

    Entry[BOARD_SIZE] internal _topFeeders;
    Entry[BOARD_SIZE] internal _topPoisoners;

    // ─── Events ─────────────────────────────────────────────────────────────
    event Born(string name, uint64 deadline);
    event Fed(address indexed by, uint64 newDeadline, uint64 secondsLeftBefore);
    event Poisoned(address indexed by, uint64 newDeadline);
    event Died(Cause cause, address lastFeeder, address killer, uint64 diedAt);

    // ─── Errors ─────────────────────────────────────────────────────────────
    error AlreadyDead();
    error StillAlive();
    error CoolingDown(uint64 readyAt);

    constructor(string memory name_) {
        name = name_;
        bornAt = uint64(block.timestamp);
        deadline = uint64(block.timestamp + STARVE_AFTER);
        lastFeeder = msg.sender; // whoever deploys it gives it its first meal
        emit Born(name_, deadline);
    }

    // ─── Actions ────────────────────────────────────────────────────────────

    /// @notice Feed the pet: its clock goes back to a full 24 hours.
    /// @dev If it already starved, this call buries it instead (and still succeeds,
    ///      so the death is written to the chain).
    function feed() external {
        if (_settleIfStarved()) return;
        _cooldown();

        uint64 left = deadline - uint64(block.timestamp);
        if (left < closestCall) closestCall = left;

        deadline = uint64(block.timestamp + STARVE_AFTER);
        lastFeeder = msg.sender;
        feedCount++;
        if (feedsBy[msg.sender]++ == 0) uniqueFeeders++;
        _rank(_topFeeders, msg.sender, feedsBy[msg.sender]);

        emit Fed(msg.sender, deadline, left);
    }

    /// @notice Poison the pet: takes an hour off its clock. Land the last dose and
    ///         your address goes on the gravestone as its killer.
    function poison() external {
        if (_settleIfStarved()) return;
        _cooldown();

        poisonCount++;
        if (poisonsBy[msg.sender]++ == 0) uniquePoisoners++;
        _rank(_topPoisoners, msg.sender, poisonsBy[msg.sender]);

        uint64 nowTs = uint64(block.timestamp);
        if (deadline <= nowTs + POISON_DAMAGE) {
            deadline = nowTs;
            emit Poisoned(msg.sender, nowTs);
            _bury(Cause.Poisoned, msg.sender, nowTs);
        } else {
            deadline -= uint64(POISON_DAMAGE);
            emit Poisoned(msg.sender, deadline);
        }
    }

    /// @notice Write the gravestone of a pet that starved. Anyone can call this.
    function bury() external {
        if (buried) revert AlreadyDead();
        if (block.timestamp < deadline) revert StillAlive();
        _bury(Cause.Starved, address(0), deadline);
    }

    // ─── Views ──────────────────────────────────────────────────────────────

    function isAlive() public view returns (bool) {
        return !buried && block.timestamp < deadline;
    }

    function secondsLeft() public view returns (uint256) {
        return isAlive() ? deadline - block.timestamp : 0;
    }

    /// @notice The gravestone. Before burial it shows what would be carved if it
    ///         starved right now; check `buried` / `isAlive` to tell them apart.
    function gravestone() public view returns (Gravestone memory g) {
        if (buried) return _grave;
        g = Gravestone({
            diedAt: deadline,
            lifespan: deadline - bornAt,
            lastFeeder: lastFeeder,
            killer: address(0),
            cause: isAlive() ? Cause.None : Cause.Starved,
            feeds: feedCount,
            poisons: poisonCount,
            uniqueFeeders: uniqueFeeders
        });
    }

    function topFeeders() external view returns (Entry[BOARD_SIZE] memory) {
        return _topFeeders;
    }

    function topPoisoners() external view returns (Entry[BOARD_SIZE] memory) {
        return _topPoisoners;
    }

    /// @notice Everything a frontend needs in one call.
    function status()
        external
        view
        returns (
            bool alive,
            bool isBuried,
            uint64 deadline_,
            uint64 bornAt_,
            uint32 feeds,
            uint32 poisons,
            uint32 feeders,
            uint32 poisoners,
            address lastFeeder_,
            uint64 closestCall_
        )
    {
        return (
            isAlive(),
            buried,
            deadline,
            bornAt,
            feedCount,
            poisonCount,
            uniqueFeeders,
            uniquePoisoners,
            lastFeeder,
            closestCall
        );
    }

    /// @notice The pet's portrait, drawn entirely from on-chain state.
    function svg() external view returns (string memory) {
        string memory body = isAlive() ? _drawPet() : _drawGrave();
        return string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400" font-family="monospace">', body, "</svg>"
        );
    }

    /// @notice Ready-to-use data URI of the portrait.
    function imageURI() external view returns (string memory) {
        return string.concat("data:image/svg+xml;base64,", _b64(bytes(this.svg())));
    }

    // ─── Internals: rules ───────────────────────────────────────────────────

    function _settleIfStarved() internal returns (bool) {
        if (buried) revert AlreadyDead();
        if (block.timestamp >= deadline) {
            _bury(Cause.Starved, address(0), deadline);
            return true;
        }
        return false;
    }

    function _cooldown() internal {
        uint64 readyAt = lastActionAt[msg.sender] + uint64(COOLDOWN);
        if (lastActionAt[msg.sender] != 0 && block.timestamp < readyAt) revert CoolingDown(readyAt);
        lastActionAt[msg.sender] = uint64(block.timestamp);
    }

    function _bury(Cause cause, address killer, uint64 diedAt) internal {
        buried = true;
        _grave = Gravestone({
            diedAt: diedAt,
            lifespan: diedAt - bornAt,
            lastFeeder: lastFeeder,
            killer: killer,
            cause: cause,
            feeds: feedCount,
            poisons: poisonCount,
            uniqueFeeders: uniqueFeeders
        });
        emit Died(cause, lastFeeder, killer, diedAt);
    }

    /// @dev Keeps a top-10 board sorted by count, highest first.
    function _rank(Entry[BOARD_SIZE] storage board, address who, uint32 count) internal {
        uint256 i = BOARD_SIZE;
        for (uint256 j; j < BOARD_SIZE; j++) {
            if (board[j].who == who) {
                i = j;
                break;
            }
        }
        if (i == BOARD_SIZE) {
            if (count <= board[BOARD_SIZE - 1].count) return;
            i = BOARD_SIZE - 1;
            board[i].who = who;
        }
        board[i].count = count;
        while (i > 0 && board[i - 1].count < board[i].count) {
            Entry memory tmp = board[i - 1];
            board[i - 1] = board[i];
            board[i] = tmp;
            i--;
        }
    }

    // ─── Internals: drawing ─────────────────────────────────────────────────

    function _drawPet() internal view returns (string memory) {
        uint256 left = deadline - block.timestamp;
        uint256 ageDays = (block.timestamp - bornAt) / 1 days;
        uint256 hue = (uint256(uniqueFeeders) * 47 + 140) % 360;
        bool hungry = left < 6 hours;
        uint256 r = 70 + (ageDays > 30 ? 30 : ageDays) * 2; // grows for its first month

        string memory fill = string.concat(
            "hsl(", _u(hue), ",", hungry ? "25" : "70", "%,", hungry ? "52" : "62", "%)"
        );

        return string.concat(
            '<rect width="400" height="400" fill="#14132b"/>',
            _stars(),
            _sprouts(r),
            '<ellipse cx="200" cy="245" rx="', _u(r + 10), '" ry="', _u(r), '" fill="', fill, '"/>',
            _spots(r),
            _scars(),
            _face(left),
            _label(string.concat("day ", _u(ageDays), " | fed by ", _u(uniqueFeeders), " wallets"))
        );
    }

    function _stars() internal view returns (string memory s) {
        for (uint256 i; i < 14; i++) {
            uint256 h = uint256(keccak256(abi.encode("star", i, bornAt)));
            s = string.concat(
                s, '<circle cx="', _u(h % 400), '" cy="', _u((h >> 16) % 140), '" r="1.5" fill="#fff" opacity=".6"/>'
            );
        }
    }

    /// @dev One leaf on its head for each different wallet that fed it, up to 9.
    function _sprouts(uint256 r) internal view returns (string memory s) {
        uint256 n = uniqueFeeders > 9 ? 9 : uniqueFeeders;
        uint256 top = 245 - r;
        for (uint256 i; i < n; i++) {
            uint256 x = 200 + i * 14 - (n - 1) * 7;
            uint256 h = 22 + (i % 3) * 8;
            s = string.concat(
                s,
                '<path d="M', _u(x), " ", _u(top + 6), " q -10 -", _u(h / 2), " 0 -", _u(h),
                " q 10 ", _u(h / 2), " 0 ", _u(h), 'z" fill="#7fd67a" stroke="#3c8a3a" stroke-width="2"/>'
            );
        }
    }

    /// @dev Green blotches, one per poison, up to 12.
    function _spots(uint256 r) internal view returns (string memory s) {
        uint256 n = poisonCount > 12 ? 12 : poisonCount;
        for (uint256 i; i < n; i++) {
            uint256 h = uint256(keccak256(abi.encode("spot", i, bornAt)));
            uint256 x = 200 - r + 15 + h % (2 * r - 30);
            uint256 y = 245 + r / 3 - (h >> 32) % (r / 2 + 1);
            s = string.concat(
                s, '<circle cx="', _u(x), '" cy="', _u(y), '" r="', _u(5 + (h >> 64) % 7), '" fill="#9be13b" opacity=".75"/>'
            );
        }
    }

    /// @dev Near-death experiences leave marks: a scar under an hour, a bandage under 10 minutes.
    function _scars() internal view returns (string memory) {
        if (closestCall < 10 minutes) {
            return '<g transform="rotate(-25 150 215)"><rect x="128" y="207" width="46" height="16" rx="4" fill="#f4e1c1" stroke="#b9a27a"/><line x1="151" y1="207" x2="151" y2="223" stroke="#b9a27a"/></g>';
        }
        if (closestCall < 1 hours) {
            return '<path d="M135 200 l30 22 M142 202 l-6 8 M152 209 l-6 8 M161 216 l-6 8" stroke="#6b2737" stroke-width="3" fill="none"/>';
        }
        return "";
    }

    function _face(uint256 left) internal pure returns (string memory) {
        string memory eyes = left < 6 hours
            ? '<path d="M165 232 h22 M213 232 h22" stroke="#111" stroke-width="5" stroke-linecap="round"/>'
            : '<circle cx="176" cy="230" r="10" fill="#111"/><circle cx="224" cy="230" r="10" fill="#111"/><circle cx="179" cy="226" r="3" fill="#fff"/><circle cx="227" cy="226" r="3" fill="#fff"/>';
        string memory mouth;
        if (left > 12 hours) mouth = '<path d="M180 262 q20 18 40 0" stroke="#111" stroke-width="4" fill="none" stroke-linecap="round"/>';
        else if (left > 6 hours) mouth = '<path d="M182 266 h36" stroke="#111" stroke-width="4" stroke-linecap="round"/>';
        else mouth = '<path d="M180 272 q20 -16 40 0" stroke="#111" stroke-width="4" fill="none" stroke-linecap="round"/>';
        return string.concat(eyes, mouth);
    }

    function _drawGrave() internal view returns (string memory) {
        Gravestone memory g = gravestone();
        string memory epitaph = g.cause == Cause.Poisoned
            ? string.concat(
                '<text x="200" y="302" text-anchor="middle" font-size="11" fill="#4a1d1d">poisoned by</text>',
                '<text x="200" y="317" text-anchor="middle" font-size="8.5" fill="#4a1d1d">', _addr(g.killer), "</text>"
            )
            : '<text x="200" y="305" text-anchor="middle" font-size="11" fill="#4a1d1d">it starved</text>';
        return string.concat(
            '<rect width="400" height="400" fill="#1d1f24"/>',
            '<rect y="330" width="400" height="70" fill="#2c3a2a"/>',
            '<path d="M80 340 V150 a120 110 0 0 1 240 0 V340 z" fill="#8c8f96" stroke="#5d6066" stroke-width="4"/>',
            '<text x="200" y="125" text-anchor="middle" font-size="34" fill="#2a2b2f">R.I.P.</text>',
            '<text x="200" y="160" text-anchor="middle" font-size="18" fill="#2a2b2f">', _esc(name), "</text>",
            _graveStats(g),
            '<text x="200" y="262" text-anchor="middle" font-size="11" fill="#2a2b2f">last fed by</text>',
            '<text x="200" y="278" text-anchor="middle" font-size="8.5" fill="#2a2b2f">', _addr(g.lastFeeder), "</text>",
            epitaph,
            _label("this contract is locked forever")
        );
    }

    function _graveStats(Gravestone memory g) internal pure returns (string memory) {
        return string.concat(
            '<text x="200" y="195" text-anchor="middle" font-size="13" fill="#2a2b2f">lived ',
            _u(g.lifespan / 1 days), "d ", _u((g.lifespan % 1 days) / 1 hours), "h</text>",
            '<text x="200" y="222" text-anchor="middle" font-size="11" fill="#2a2b2f">',
            _u(g.feeds), " feeds | ", _u(g.poisons), " poisons</text>",
            '<text x="200" y="240" text-anchor="middle" font-size="11" fill="#2a2b2f">loved by ',
            _u(g.uniqueFeeders), " wallets</text>"
        );
    }

    function _label(string memory text) internal view returns (string memory) {
        return string.concat(
            '<text x="200" y="378" text-anchor="middle" font-size="14" fill="#e8e6ff">', _esc(name), "</text>",
            '<text x="200" y="394" text-anchor="middle" font-size="10" fill="#9a97c4">', text, "</text>"
        );
    }

    // ─── Internals: strings ─────────────────────────────────────────────────

    function _u(uint256 v) internal pure returns (string memory) {
        if (v == 0) return "0";
        uint256 len;
        for (uint256 t = v; t != 0; t /= 10) len++;
        bytes memory b = new bytes(len);
        while (v != 0) {
            b[--len] = bytes1(uint8(48 + v % 10));
            v /= 10;
        }
        return string(b);
    }

    function _addr(address a) internal pure returns (string memory) {
        bytes memory hexChars = "0123456789abcdef";
        bytes memory b = new bytes(42);
        b[0] = "0";
        b[1] = "x";
        uint160 v = uint160(a);
        for (uint256 i = 41; i > 1; i--) {
            b[i] = hexChars[v & 0xf];
            v >>= 4;
        }
        return string(b);
    }

    /// @dev The name is set once by the deployer, but escape it anyway so it can't break the SVG.
    function _esc(string memory s) internal pure returns (string memory) {
        bytes memory src = bytes(s);
        bytes memory out;
        for (uint256 i; i < src.length; i++) {
            bytes1 c = src[i];
            if (c == "<") out = bytes.concat(out, "&lt;");
            else if (c == ">") out = bytes.concat(out, "&gt;");
            else if (c == "&") out = bytes.concat(out, "&amp;");
            else if (c == '"') out = bytes.concat(out, "&quot;");
            else out = bytes.concat(out, c);
        }
        return string(out);
    }

    function _b64(bytes memory data) internal pure returns (string memory) {
        bytes memory table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        if (data.length == 0) return "";
        bytes memory out = new bytes(4 * ((data.length + 2) / 3));
        uint256 j;
        for (uint256 i; i < data.length; i += 3) {
            uint256 n = uint256(uint8(data[i])) << 16;
            if (i + 1 < data.length) n |= uint256(uint8(data[i + 1])) << 8;
            if (i + 2 < data.length) n |= uint256(uint8(data[i + 2]));
            out[j++] = table[(n >> 18) & 63];
            out[j++] = table[(n >> 12) & 63];
            out[j++] = i + 1 < data.length ? table[(n >> 6) & 63] : bytes1("=");
            out[j++] = i + 2 < data.length ? table[n & 63] : bytes1("=");
        }
        return string(out);
    }
}
