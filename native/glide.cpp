// User scrolling gesture: native viewport movement, edge feedback and overview ordering.
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/version.h>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/workspace/HLWorkspace.hpp>
#include <hyprland/src/layout/space/Space.hpp>
#include <hyprland/src/layout/target/WindowTarget.hpp>
#include <hyprland/src/layout/algorithm/Algorithm.hpp>
#include <hyprland/src/layout/algorithm/tiled/scrolling/ScrollingAlgorithm.hpp>
#include <hyprland/src/ipc/s2/S2.hpp>
#include <algorithm>
#include <cmath>
#include <charconv>
#include <stdexcept>
#include <optional>
#include <json/json.h>
#include <hyprland/src/pointer/PointerManager.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/managers/input/trackpad/TrackpadGestures.hpp>
#include <hyprland/src/desktop/view/window/WindowMetadata.hpp>
extern "C" {
#include <lua.h>
#include <lauxlib.h>
}
using Layout::Tiled::CScrollingAlgorithm;
using Layout::Tiled::SScrollingData;
struct Context {
    CScrollingAlgorithm* layout = nullptr;
    SP<SScrollingData> data;
    double width = 0, offset = 0, limit = 0;
};
static Context context() {
    Context result;
    const auto monitor = Desktop::focusState()->monitor();
    if (!monitor) return result;
    const auto workspace = monitor->m_activeSpecialWorkspace ? monitor->m_activeSpecialWorkspace : monitor->m_activeWorkspace;
    if (!workspace || !workspace->space()) return result;
    const auto algorithm = workspace->space()->algorithm();
    if (!algorithm || !algorithm->tiledAlgo()) return result;
    result.layout = dynamic_cast<CScrollingAlgorithm*>(algorithm->tiledAlgo().get());
    if (!result.layout) return result;
    auto column = result.layout->currentColumn();
    if (!column) column = result.layout->getColumnAtViewportCenter();
    if (!column) for (const auto& weak : workspace->space()->targets()) {
        const auto target = weak.lock();
        if (!target) continue;
        const auto entry = result.layout->dataFor(target);
        if (entry) column = entry->column.lock();
        if (column) break;
    }
    result.data = column ? column->scrollingData.lock() : nullptr;
    result.width = result.layout->primaryViewportSize();
    if (!result.data || result.width <= 0) { result.layout = nullptr; return result; }
    result.offset = result.layout->normalizedTapeOffset() * result.width;
    result.limit = std::max(0.0, result.data->maxWidth() - result.width);
    return result;
}
// Keep an edge reveal stable across compositor recalculations. The controller's
// public inhibitor belongs to this reveal only and is restored on exit.
static WP<SScrollingData> edgeData;
static std::optional<Layout::Tiled::SScrollInhibitor> edgePrevious;
static void releaseEdge(bool reset = false) {
    const auto data = edgeData.lock();
    if (data && edgePrevious) {
        data->controller->getScrollInhibitor() = *edgePrevious;
        if (reset && data->algorithm) {
            const double limit=std::max(0.0,data->maxWidth()-data->algorithm->primaryViewportSize());
            data->controller->setOffset(std::clamp(data->controller->getOffset(),0.0,limit));
            data->recalculate();
        }
    }
    edgeData.reset();edgePrevious.reset();
}
static void moveTo(Context& view, double target) {
    if (edgePrevious && edgeData.lock() != view.data) releaseEdge(true);
    if (target < 0 || target > view.limit) {
        auto& inhibitor = view.data->controller->getScrollInhibitor();
        if (!edgePrevious) {
            if (inhibitor.isInhibited) return;
            edgePrevious=inhibitor;edgeData=view.data;
        }
        inhibitor = {.isInhibited=true,.offsetWhenInhibited=target};
        view.data->controller->setOffset(target);
        view.data->recalculate();
    } else {
        releaseEdge();
        view.layout->moveTape(view.offset-target);
    }
    view.offset = view.layout->normalizedTapeOffset()*view.width;
}
static std::string lastFeedback;
static void feedback(const Context& view) {
    std::string side = "closed";
    double progress = 0;
    if (view.layout && view.offset < -0.5) { side = "left"; progress = -view.offset / (view.width * 0.4); }
    else if (view.layout && view.offset > view.limit + 0.5) { side = "right"; progress = (view.offset-view.limit) / (view.width * 0.4); }
    const int amount = std::clamp(static_cast<int>(std::round(progress*1000)),0,1000);
    const auto monitor = Desktop::focusState()->monitor();
    const std::string payload = side + "," + std::to_string(amount) + "," + (monitor ? monitor->m_name : "");
    if (payload == lastFeedback) return;
    lastFeedback = payload;
    IPC::Socket2::sock()->postEvent({.event="glidescroll",.data=payload});
}
static int move(lua_State* state) {
    const double requested = luaL_checknumber(state,1);
    const bool edges = lua_toboolean(state,2);
    auto view = context();
    if (!view.layout || !std::isfinite(requested)) { lua_pushnil(state); return 1; }
    const double reveal = edges ? view.width*0.4 : 0;
    const double target = std::clamp(view.offset-requested,-reveal,view.limit+reveal);
    const double applied = view.offset-target;
    moveTo(view,target);
    feedback(view);
    lua_pushnumber(state,applied);
    return 1;
}
static void settleView(bool edges) {
    auto view = context();
    if (!view.layout) { feedback(view); return; }
    const double reveal = view.width*0.4;
    if (edges && (view.offset < -reveal*0.35 || view.offset > view.limit+reveal*0.35)) {
        const double target = view.offset < 0 ? -reveal : view.limit+reveal;
        moveTo(view,target);
    } else {
        const double clamped = std::clamp(view.offset,0.0,view.limit);
        moveTo(view,clamped);
        const auto landed = view.layout->snapToProjectedOffset(view.layout->normalizedTapeOffset());
        if (landed) view.layout->focusColumn(landed);
        view = context();
    }
    feedback(view);
}
static int settle(lua_State* state) { settleView(lua_toboolean(state,1)); return 0; }
static int closeEdge(lua_State*) {
    const bool revealed=edgePrevious.has_value();
    releaseEdge(true);
    if (revealed) settleView(false); else feedback(context());
    return 0;
}
// Deliberate, repeat-limited bar steps share the continuous gesture viewport.
// An outward step opens the edge; another crosses to the opposite bookend.
static int barStep(lua_State* state) {
    const int direction=luaL_checkinteger(state,1)<0 ? -1 : 1;
    const bool edges=lua_toboolean(state,2);
    auto view=context();
    if(!view.layout || view.data->columns.empty()) {lua_pushboolean(state,false);return 1;}
    const auto active=Desktop::focusState()->window();
    if(active && Fullscreen::controller()->getFullscreenModes(active).internal==Fullscreen::FSMODE_FULLSCREEN) {lua_pushboolean(state,false);return 1;}
    const bool left=view.offset < -0.5, right=view.offset>view.limit+0.5;
    if(left||right) {
        if((left&&direction>0)||(right&&direction<0)||!edges) {
            releaseEdge(true);settleView(false);
        } else {
            releaseEdge(true);
            view.layout->focusColumn(left?view.data->columns.back():view.data->columns.front());
            view=context();
            if(view.layout) moveTo(view,left?view.limit+view.width*0.4:-view.width*0.4);
        }
    } else {
        auto current=view.layout->currentColumn();
        if(!current)current=view.layout->getColumnAtViewportCenter();
        const auto next=direction<0?view.data->prev(current):view.data->next(current);
        if(next) {releaseEdge(true);view.layout->focusColumn(next);view.data->fitCol(next);}
        else if(edges)moveTo(view,direction<0?-view.width*0.4:view.limit+view.width*0.4);
    }
    feedback(context());lua_pushboolean(state,true);return 1;
}
static int status(lua_State* state) {
    const auto view=context();
    lua_newtable(state);
    lua_pushnumber(state,view.offset);lua_setfield(state,-2,"offset");
    lua_pushnumber(state,view.limit);lua_setfield(state,-2,"limit");
    lua_pushboolean(state,edgePrevious.has_value());lua_setfield(state,-2,"edge");
    return 1;
}
static int sendFeedback(lua_State*) { feedback(context()); return 0; }
static PHLWINDOW windowFor(const char* value) {
    if (!value) return nullptr;
    std::string text(value);
    if (text.starts_with("0x")) text.erase(0,2);
    uintptr_t address = 0;
    const auto parsed = std::from_chars(text.data(),text.data()+text.size(),address,16);
    if (parsed.ec != std::errc{} || parsed.ptr != text.data()+text.size()) return nullptr;
    for (const auto& window : Desktop::windowState()->windows())
        if (reinterpret_cast<uintptr_t>(window.get()) == address && window->mapped()) return window;
    return nullptr;
}
static int reorder(lua_State* state) {
    const auto source = windowFor(luaL_checkstring(state,1));
    const auto target = windowFor(luaL_checkstring(state,2));
    auto view = context();
    bool changed = false;
    if (view.layout && source && target && source != target && source->m_workspace == target->m_workspace && !source->isFloating() && !target->isFloating()) {
        const auto from = view.layout->dataFor(source->layoutTarget());
        const auto to = view.layout->dataFor(target->layoutTarget());
        if (from && to) {
            const auto first = from->column.lock(), second = to->column.lock();
            if (first && second && first != second) {
                auto a = view.data->idx(first), b = view.data->idx(second);
                if (a >= 0 && b >= 0) {
                    const int step = a < b ? 1 : -1;
                    while (a != b) {
                        std::swap(view.data->columns[a],view.data->columns[a+step]);
                        view.data->controller->swapStrips(a,a+step);
                        a += step;
                    }
                    view.data->recalculate();
                    changed = true;
                }
            } else if (first && first == second) {
                view.layout->swapTargets(source->layoutTarget(),target->layoutTarget());
                changed = true;
            }
        }
    }
    lua_pushboolean(state,changed);
    return 1;
}
static std::optional<double> previewOffset;
static std::string previewWorkspace;
static std::string workspaceName() {
    const auto mon = Desktop::focusState()->monitor();
    if (!mon) return "";
    const auto ws = mon->m_activeSpecialWorkspace ? mon->m_activeSpecialWorkspace : mon->m_activeWorkspace;
    return ws ? ws->addressableName() : "";
}
static int previewBegin(lua_State*) {
    auto view = context();
    if (view.layout && !previewOffset) { previewOffset=view.offset; previewWorkspace=workspaceName(); }
    return 0;
}
static int previewEnd(lua_State*) {
    auto view = context();
    if (previewOffset && view.layout && previewWorkspace==workspaceName()) {
        const double target = std::clamp(*previewOffset,0.0,view.limit);
        view.layout->moveTape(view.offset-target);
    }
    previewOffset.reset();previewWorkspace.clear();
    return 0;
}
static int previewWindow(lua_State* state) {
    const auto window = windowFor(luaL_checkstring(state,1));
    auto view = context();
    if (!window || !view.layout || !view.layout->dataFor(window->layoutTarget())) { lua_pushboolean(state,false); return 1; }
    const auto area = view.layout->usableArea();
    const auto pos = window->position(Desktop::View::IGeometric::GEOMETRIC_GOAL);
    const auto size = window->size(Desktop::View::IGeometric::GEOMETRIC_GOAL);
    const double delta = area.x+area.w/2-pos.x-size.x/2;
    const double target = std::clamp(view.offset-delta,0.0,view.limit);
    view.layout->moveTape(view.offset-target);
    lua_pushboolean(state,true);return 1;
}
// Resize the native column directly, including offscreen columns, without
// changing focus or calling the layout dispatcher's viewport-fitting path.
static int resizeWidth(lua_State* state) {
    const auto window=windowFor(luaL_checkstring(state,1));
    const double requested=luaL_checknumber(state,2);
    auto view=context();
    if (!window || !view.layout || !std::isfinite(requested) || window->isFloating()) { lua_pushnil(state);return 1; }
    const auto entry=view.layout->dataFor(window->layoutTarget());
    const auto column=entry ? entry->column.lock() : nullptr;
    if (!column || column->scrollingData.lock()!=view.data || !view.data->controller->isPrimaryHorizontal()) { lua_pushnil(state);return 1; }
    const double current=window->size(Desktop::View::IGeometric::GEOMETRIC_GOAL).x;
    const double wanted=std::clamp(requested,std::min(160.0,view.width),view.width);
    const double ratio=std::clamp(column->getColumnWidth()+(wanted-current)/view.width,0.05,1.0);
    column->setColumnWidth(ratio);
    view.data->recalculate();
    lua_pushnumber(state,window->size(Desktop::View::IGeometric::GEOMETRIC_GOAL).x);return 1;
}
// Socket2 truncates an event's data at 1024 bytes. Only large snapshots need
// framing; frequent gesture progress events keep their original single packet.
// The serialized body is ASCII, so a 400-byte chunk needs at most 800 bytes
// when quoted in its envelope, leaving space for the framing fields.
static void postOverview(const Json::Value& event) {
    Json::StreamWriterBuilder writer;
    writer["indentation"]="";writer["emitUTF8"]=false;
    const std::string body=Json::writeString(writer,event);
    if(body.size()<=900) {
        IPC::Socket2::sock()->postEvent({.event="glideoverview",.data=body});return;
    }
    static uint64_t sequence=0;
    const std::string id=std::to_string(++sequence);
    constexpr size_t CHUNK=400;
    const size_t count=(body.size()+CHUNK-1)/CHUNK;
    for(size_t i=0;i<count;i++) {
        Json::Value packet;
        packet["stream"]=id;packet["part"]=static_cast<Json::UInt>(i);
        packet["parts"]=static_cast<Json::UInt>(count);packet["chunk"]=body.substr(i*CHUNK,CHUNK);
        IPC::Socket2::sock()->postEvent({.event="glideoverview",.data=Json::writeString(writer,packet)});
    }
}
// One compositor event per gesture sample; no subprocess, focus, or layout work.
static int overviewFrame(lua_State* state) {
    const std::string phase=luaL_checkstring(state,1);
    const double raw=luaL_checknumber(state,2);
    if (!std::isfinite(raw) || (phase!="begin" && phase!="update" && phase!="end" && phase!="open" && phase!="focus" && phase!="prepare" && phase!="plan" && phase!="selection")) return 0;
    Json::Value event;
    event["target"]=std::string(luaL_optstring(state,3,"glide")).substr(0,64);
    event["phase"]=phase;event["progress"]=std::clamp(raw,0.0,1.0);
    if (phase=="begin" || phase=="open" || phase=="focus" || phase=="prepare" || phase=="plan" || phase=="selection") {
        const auto mon=Desktop::focusState()->monitor();
        if (!mon) return 0;
        const auto ws=mon->m_activeSpecialWorkspace ? mon->m_activeSpecialWorkspace : mon->m_activeWorkspace;
        if (!ws) return 0;
        const auto focused=Desktop::focusState()->window();
        event["monitor"]=mon->m_name;
        const auto cursor=Pointer::mgr()->position()-mon->m_position;
        event["cursor"]["x"]=cursor.x;event["cursor"]["y"]=cursor.y;
        auto& snapshot=event["snapshot"];
        snapshot["active"]["address"]=ws->addressableName();
        snapshot["origin"]["x"]=mon->m_position.x;snapshot["origin"]["y"]=mon->m_position.y;
        snapshot["clients"]=Json::Value(Json::arrayValue);
        Vector2D plannedShift;
        if (phase=="plan") {
            const auto target=windowFor(luaL_optstring(state,4,""));
            auto view=context();
            const auto entry=(target && view.layout) ? view.layout->dataFor(target->layoutTarget()) : nullptr;
            const auto column=entry ? entry->column.lock() : nullptr;
            if (column && column->scrollingData.lock()==view.data && view.data->columns.size()>1) {
                const auto index=view.data->idx(column);
                if(index<0||static_cast<size_t>(index)>=view.data->controller->stripCount())return 0;
                const double previous=view.data->controller->getOffset();
                view.data->controller->fitStrip(index,view.layout->usableArea());
                const double projected=view.data->controller->getOffset();
                view.data->controller->setOffset(previous);
                const double delta=(previous-projected)*(view.data->controller->isReversed()?-1:1);
                if(view.data->controller->isPrimaryHorizontal())plannedShift.x=delta;else plannedShift.y=delta;
            }
        }
        const auto type=(raw>0.5 || phase=="focus" || phase=="plan" || phase=="selection") ? Desktop::View::IGeometric::GEOMETRIC_GOAL : Desktop::View::IGeometric::GEOMETRIC_CURRENT;
        for (const auto& w:Desktop::windowState()->windows()) {
            if (!w->mapped() || w->isFloating() || w->m_workspace!=ws || w->metadata().title()=="ash-turnstile-buffer") continue;
            const auto pos=w->position(type)+plannedShift, size=w->size(type);
            Json::Value item;
            item["address"]=std::format("0x{:x}",reinterpret_cast<uintptr_t>(w.get()));
            item["title"]=w->metadata().title().substr(0,256);item["class"]=w->metadata().appID().substr(0,128);
            item["at"].append(pos.x);item["at"].append(pos.y);
            item["size"].append(size.x);item["size"].append(size.y);
            item["workspace"]["address"]=ws->addressableName();item["focusHistoryID"]=w==focused?0:1;
            snapshot["clients"].append(item);
        }
    }
    postOverview(event);
    return 0;
}
// A fullscreen pull changes only the window's animated presentation until the
// deliberate boundary is crossed. Column widths and layout targets stay intact.
struct SFullscreenPull {
    PHLWINDOWREF window;
    PHLWORKSPACEREF workspace;
    Vector2D savedPosition, savedSize, startPosition, startSize;
    Fullscreen::SFullscreenMode mode;
    double progress=0;
    bool active=false, latched=false;
};
static SFullscreenPull fullscreenPull;
static void stopFullscreenPull(bool animate=true) {
    const auto window=fullscreenPull.window.lock();
    if(window && window->mapped() && fullscreenPull.active && !fullscreenPull.latched) {
        const auto mode=Fullscreen::controller()->getFullscreenModes(window);
        // An external fullscreen command owns any geometry it has just changed.
        if(mode.internal==fullscreenPull.mode.internal && mode.client==fullscreenPull.mode.client) {
            if(animate) { window->move(fullscreenPull.savedPosition);window->resize(fullscreenPull.savedSize); }
            else {window->positionAnimation()->setValueAndWarp(fullscreenPull.savedPosition);window->sizeAnimation()->setValueAndWarp(fullscreenPull.savedSize);}
            window->presentation().updateDecorations();
            if(const auto monitor=window->m_monitor.lock())g_pHyprRenderer->damageMonitor(monitor);
        }
    }
    fullscreenPull={};
}
static int fullscreenPullAction(lua_State* state) {
    const std::string phase=luaL_checkstring(state,1);
    const double raw=luaL_optnumber(state,2,0);
    if(phase=="cancel" || phase=="end") {stopFullscreenPull();return 0;}
    if(phase=="status") {
        lua_newtable(state);
        lua_pushboolean(state,fullscreenPull.active);lua_setfield(state,-2,"active");
        lua_pushboolean(state,fullscreenPull.latched);lua_setfield(state,-2,"latched");
        lua_pushnumber(state,fullscreenPull.progress);lua_setfield(state,-2,"progress");return 1;
    }
    if(phase=="begin") {
        stopFullscreenPull();
        const auto window=Desktop::focusState()->window();
        const auto view=context();
        if(!window || !window->mapped() || window->isFloating() || !view.layout || !view.layout->dataFor(window->layoutTarget())){lua_pushboolean(state,false);return 1;}
        fullscreenPull.window=window;fullscreenPull.workspace=window->m_workspace;
        fullscreenPull.savedPosition=window->position(Desktop::View::IGeometric::GEOMETRIC_GOAL);
        fullscreenPull.savedSize=window->size(Desktop::View::IGeometric::GEOMETRIC_GOAL);
        fullscreenPull.startPosition=window->position(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
        fullscreenPull.startSize=window->size(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
        fullscreenPull.mode=Fullscreen::controller()->getFullscreenModes(window);
        fullscreenPull.active=true;lua_pushboolean(state,true);return 1;
    }
    const auto window=fullscreenPull.window.lock();
    const auto monitor=window ? window->m_monitor.lock() : nullptr;
    if(phase!="update" || !std::isfinite(raw) || !fullscreenPull.active || !window || !window->mapped() || !monitor || Desktop::focusState()->window()!=window || window->m_workspace!=fullscreenPull.workspace.lock()) {
        stopFullscreenPull();lua_pushnil(state);return 1;
    }
    if(fullscreenPull.latched){lua_pushboolean(state,true);return 1;}
    const auto mode=Fullscreen::controller()->getFullscreenModes(window);
    if(mode.internal!=fullscreenPull.mode.internal || mode.client!=fullscreenPull.mode.client){stopFullscreenPull();lua_pushnil(state);return 1;}
    fullscreenPull.progress=std::clamp(raw,0.0,1.0);
    if(raw>=1.0) {
        // Latch once. Reversing or lifting after the boundary does not undo it.
        fullscreenPull.latched=true;
        const auto target=fullscreenPull.mode.internal==Fullscreen::FSMODE_FULLSCREEN ? Fullscreen::FSMODE_NONE : Fullscreen::FSMODE_FULLSCREEN;
        Fullscreen::controller()->setFullscreenMode(window,target,target,false);
        g_pHyprRenderer->damageMonitor(monitor);
        lua_pushboolean(state,true);return 1;
    }
    const auto box=monitor->logicalBox();
    const bool shrinking=fullscreenPull.mode.internal==Fullscreen::FSMODE_FULLSCREEN;
    const Vector2D amount=shrinking ? Vector2D{-100,-60} : Vector2D{std::min(100.0,std::max(0.0,box.w-fullscreenPull.startSize.x)),std::min(60.0,std::max(0.0,box.h-fullscreenPull.startSize.y))};
    const auto growth=amount*fullscreenPull.progress;
    window->positionAnimation()->setValueAndWarp(fullscreenPull.startPosition-growth/2.0);
    window->sizeAnimation()->setValueAndWarp(fullscreenPull.startSize+growth);
    window->presentation().updateDecorations();
    g_pHyprRenderer->damageMonitor(monitor);
    lua_pushboolean(state,false);return 1;
}
static int claimFourFingerSwipes(lua_State*) {
    for(const auto* direction:{"left","right","up","down","horizontal","vertical"})
        for(const bool inhibitOverride:{false,true})
            (void)g_pTrackpadGestures->removeGesture(4,g_pTrackpadGestures->dirForString(direction),Input::HL_MODIFIER_NONE,1.F,inhibitOverride);
    return 0;
}
APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash()) throw std::runtime_error("glide: incompatible Hyprland ABI; rebuild with current headers");
    for (const auto& entry : {std::pair{"move",move},{"bar_step",barStep},{"settle",settle},{"close_edge",closeEdge},{"feedback",sendFeedback},{"status",status},{"reorder",reorder},{"preview_begin",previewBegin},{"preview_end",previewEnd},{"preview_window",previewWindow},{"overview_frame",overviewFrame},{"resize_width",resizeWidth},{"fullscreen_pull",fullscreenPullAction},{"claim_four_finger_swipes",claimFourFingerSwipes}})
        if (!HyprlandAPI::addLuaFunction(handle,"glide",entry.first,entry.second)) throw std::runtime_error("glide: function registration failed");
    return {"glide","Focus-free scrolling, launchpad edges and overview ordering","AshMartian","0.1.0"};
}
APICALL EXPORT void PLUGIN_EXIT() { stopFullscreenPull(false);releaseEdge(true); }
