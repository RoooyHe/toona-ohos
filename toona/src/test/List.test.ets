import localUnitTest from './LocalUnit.test';
import timelineTest from './Timeline.test';
import cacheTest from './Cache.test';
import pushTest from './Push.test';

export default function testsuite() {
  localUnitTest();
  timelineTest();
  cacheTest();
  pushTest();
}
