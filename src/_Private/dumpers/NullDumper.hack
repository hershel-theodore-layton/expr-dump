/** expr-dump is MIT licensed, see /LICENSE. */
namespace HTL\ExprDump\_Private;

final class NullDumper implements UntypedDumper {
  use BecomeAStrongRef;

  protected function __construct()[] {}

  <<__Memoize>>
  public static function instance()[]: UntypedDumper {
    return new self();
  }

  public function dump(mixed $_)[]: string {
    return 'null';
  }
}
