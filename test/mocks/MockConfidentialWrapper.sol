// SPDX-License-Identifier: MIT
// TEST-ONLY mock wrapper. Does not implement burn/ACL like the real OZ wrapper.
pragma solidity ^0.8.27;

import {ERC7984} from "@openzeppelin/confidential-contracts/token/ERC7984/ERC7984.sol";
import {IERC7984ERC20Wrapper} from "@openzeppelin/confidential-contracts/interfaces/IERC7984ERC20Wrapper.sol";
import {FHE, externalEuint64, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaMultiChainConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockConfidentialWrapper is ERC7984, IERC7984ERC20Wrapper, ZamaMultiChainConfig {
    address private _underlying;
    uint256 private _rate = 1;
    uint256 private _counter;

    struct Req {
        address recipient;
        euint64 amount;
    }
    mapping(bytes32 => Req) private _requests;

    constructor(address underlying_) ERC7984("Mock cUSDC", "cUSDC") ZamaMultiChainConfig() {
        _underlying = underlying_;
    }

    function underlying() public view override returns (address) {
        return _underlying;
    }

    function rate() public view override returns (uint256) {
        return _rate;
    }

    function mint(address to, externalEuint64 encryptedAmount, bytes calldata inputProof) external {
        euint64 amount = FHE.fromExternal(encryptedAmount, inputProof);
        _mint(msg.sender, to, amount, bytes32(0));
    }

    function wrap(address to, uint256 amount) public override returns (euint64) {
        // not used in tests
        revert("not implemented");
    }

    function unwrap(address from, address to, externalEuint64 encryptedAmount, bytes calldata inputProof)
        public
        override
        returns (bytes32)
    {
        euint64 amount = FHE.fromExternal(encryptedAmount, inputProof);
        bytes32 id = bytes32(++_counter);
        _requests[id] = Req(to, amount);
        emit UnwrapRequested(to, id, amount);
        return id;
    }

    function unwrapAmount(bytes32 unwrapRequestId) public view override returns (euint64) {
        return _requests[unwrapRequestId].amount;
    }

    function unwrapRequester(bytes32 unwrapRequestId) public view returns (address) {
        return _requests[unwrapRequestId].recipient;
    }

    function finalizeUnwrap(bytes32 unwrapRequestId, uint64 unwrapAmountCleartext, bytes calldata decryptionProof) public override {
        Req memory req = _requests[unwrapRequestId];
        require(req.recipient != address(0), "invalid unwrap request");

        bytes32[] memory handles = new bytes32[](1);
        handles[0] = euint64.unwrap(req.amount);
        FHE.checkSignatures(handles, abi.encode(unwrapAmountCleartext), decryptionProof);

        delete _requests[unwrapRequestId];
        IERC20(_underlying).transfer(req.recipient, unwrapAmountCleartext * _rate);
        emit UnwrapFinalized(req.recipient, unwrapRequestId, req.amount, unwrapAmountCleartext);
    }
}
