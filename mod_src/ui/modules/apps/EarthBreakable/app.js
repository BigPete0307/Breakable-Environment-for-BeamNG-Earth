angular.module('beamng.apps').directive('earthBreakable', ['$timeout', function ($timeout) {
  return {
    templateUrl: '/ui/modules/apps/EarthBreakable/app.html',
    replace: true,
    restrict: 'EA',
    link: function (scope) {
      scope.state = { version: '1.0.0', trees: true, props: true, status: 'Connecting...' };

      function applyState(p) {
        if (!p) return;
        $timeout(function () { scope.state = p; });
      }

      scope.$on('EarthBreakableState', function (_, payload) { applyState(payload); });

      function send(cmd) {
        if (typeof bngApi !== 'undefined' && bngApi && bngApi.engineLua) {
          bngApi.engineLua(cmd);
        }
      }

      scope.toggleTrees = function () {
        send("if extensions.earthBreakable then extensions.earthBreakable.toggleTrees() end");
      };
      scope.toggleProps = function () {
        send("if extensions.earthBreakable then extensions.earthBreakable.toggleProps() end");
      };

      send("if not extensions.earthBreakable then extensions.load('earthBreakable') end; if extensions.earthBreakable then extensions.earthBreakable.getState() end");
    }
  };
}]);
