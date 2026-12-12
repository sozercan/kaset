import Foundation

enum YouTubeAudioGuardScript {
    static let source = """
    (function() {
        'use strict';
        function level() {
            const value = window.__kasetTargetVolume;
            return typeof value === 'number' && Number.isFinite(value) ? Math.min(Math.max(value, 0), 1) : 1;
        }
        function applyPlayer(target) {
            const player = document.getElementById('movie_player');
            if (!player) { return; }
            const percent = Math.round(target * 100);
            let volumeOff = window.__kasetLastAppliedPlayerVolume !== target;
            let muteOff = volumeOff;
            try {
                const current = typeof player.getVolume === 'function' ? Number(player.getVolume()) : Number.NaN;
                if (Number.isFinite(current)) { volumeOff = Math.abs(current - percent) > 1; }
            } catch (e) {}
            try {
                const muted = typeof player.isMuted === 'function' ? player.isMuted() : null;
                if (typeof muted === 'boolean') { muteOff = muted !== (target <= 0); }
            } catch (e) {}
            try {
                if (target <= 0 && muteOff && typeof player.mute === 'function') { player.mute(); }
                if (volumeOff && typeof player.setVolume === 'function') { player.setVolume(percent); }
                if (target > 0 && muteOff && typeof player.unMute === 'function') { player.unMute(); }
                window.__kasetLastAppliedPlayerVolume = target;
            } catch (e) {}
        }
        function apply(media) {
            if (!media || typeof media.volume !== 'number') { return; }
            const target = level();
            try {
                if (target <= 0) {
                    if (!media.muted) { media.muted = true; }
                    if (Math.abs(media.volume) > 0.001) { media.volume = 0; }
                } else {
                    if (Math.abs(media.volume - target) > 0.001) { media.volume = target; }
                    if (media.muted) { media.muted = false; }
                }
            } catch (e) {}
            applyPlayer(target);
        }
        function applyNode(node) {
            if (!node) { return; }
            if (typeof HTMLMediaElement !== 'undefined' && node instanceof HTMLMediaElement) { apply(node); }
            if (typeof node.querySelectorAll === 'function') { node.querySelectorAll('video, audio').forEach(apply); }
        }
        window.__kasetApplyTargetVolume = apply;
        window.__kasetApplyTargetVolumeToAllMedia = function() {
            if (typeof document.querySelectorAll === 'function') { document.querySelectorAll('video, audio').forEach(apply); }
            applyPlayer(level());
        };
        const proto = typeof HTMLMediaElement !== 'undefined' ? HTMLMediaElement.prototype : null;
        function guardAccessor(name, marker, valueFor) {
            if (!proto || Object.prototype.hasOwnProperty.call(proto, marker)) { return; }
            const descriptor = Object.getOwnPropertyDescriptor(proto, name);
            if (!descriptor || !descriptor.configurable
                || typeof descriptor.get !== 'function' || typeof descriptor.set !== 'function') { return; }
            try {
                Object.defineProperty(proto, name, {
                    configurable: true,
                    enumerable: descriptor.enumerable,
                    get: descriptor.get,
                    set: function() { descriptor.set.call(this, valueFor(level())); }
                });
                Object.defineProperty(proto, marker, { configurable: true, value: descriptor });
            } catch (e) {}
        }
        guardAccessor('volume', '__kasetOriginalVolumeDescriptor', function(target) { return target; });
        guardAccessor('muted', '__kasetOriginalMutedDescriptor', function(target) { return target <= 0; });
        if (proto && typeof proto.play === 'function' && !proto.__kasetOriginalPlay) {
            const originalPlay = proto.play;
            try {
                Object.defineProperty(proto, '__kasetOriginalPlay', { configurable: true, value: originalPlay });
                proto.play = function() {
                    apply(this);
                    return originalPlay.apply(this, arguments);
                };
            } catch (e) {}
        }
        if (typeof document.addEventListener === 'function') {
            ['play', 'playing', 'loadedmetadata', 'canplay', 'volumechange'].forEach(function(name) {
                document.addEventListener(name, function(event) { apply(event.target); }, true);
            });
        }
        if (typeof MutationObserver === 'function' && document.documentElement) {
            const observer = new MutationObserver(function(records) {
                records.forEach(function(record) {
                    if (record.addedNodes) { record.addedNodes.forEach(applyNode); }
                });
                applyPlayer(level());
            });
            observer.observe(document.documentElement, { childList: true, subtree: true });
            window.__kasetAudioGuardObserver = observer;
        }
        window.__kasetApplyTargetVolumeToAllMedia();
    })();
    """
}
