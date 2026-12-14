# Class Branchproof::Minimizer <a id="class-Branchproof-Minimizer"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/branchproof/minimizer.rb |

Computes minimum vector or test covers for proven obligations.

## Public Instance Methods
### `call(objective:, decision_ids:)` <a id="method-i-call"></a> <a id="call-instance_method"></a>
- **@raise** [ArgumentError]

### `initialize(analysis:, evidence:, limits:, snapshot: = false)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
Use snapshot mode only when the caller has finished collecting evidence. Live
inputs can change between calls and must be read again.
- **@return** [Minimizer] a new instance of Minimizer
