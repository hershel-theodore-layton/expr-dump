/** expr-dump is MIT licensed, see /LICENSE. */
namespace HTL\ExprDump;

use namespace HH;
use namespace HH\Lib\Dict;
use namespace HTL\HH4Shim;

final class EnumDefinition {
  private function __construct(
    private string $classname,
    private dict<arraykey, string> $keys,
  )[] {}

  public static function create(HH\enumname<arraykey> $enum)[]: EnumDefinition {
    $class = HH4Shim\classname_to_class($enum);
    return new static($enum, Dict\flip($class::getValues()));
  }

  public function getClassname()[]: string {
    return $this->classname;
  }

  public function resolveRuntimeValue(arraykey $value)[]: string {
    return '\\'.$this->classname.'::'.$this->keys[$value];
  }
}
