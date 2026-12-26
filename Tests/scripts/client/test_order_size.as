// Client part of tests/order_ship_size.as: opens the build list of the home planet and
// the size dialog. Only runs when the test filter names "order_ship_size".
// The test does not move the mouse. The mouse is at a fixed place, so the build list is
// moved until the size icon is under the mouse.
from tabs.tabbar import ActiveTab;
import overlays.PlanetOverlay;
import overlays.Construction;
import overlays.ShipSizeDialog;
import dialogs.InputDialog;
import elements.GuiContextMenu;
from overlays.ContextMenu import FinanceDryDock;
import elements.GuiListbox;
import elements.GuiAccordion;
import elements.GuiSkinElement;
import elements.GuiMarkupText;
import elements.IGuiElement;
import elements.BaseGuiElement;
from gui import getGuiFocus;
from tabs.GalaxyTab import openOverlay;

PlanetOverlay@ overlay;
ShipSizeDialog@ dialog;
GuiSkinElement@ tip;
uint step = 0;
double startAt = -1.0;

//Called by test_camera when the server test focuses the home planet
void startOrderSizeTest(Object@ obj) {
	Planet@ home = cast<Planet>(obj);
	if(home is null || step != 0)
		return;
	startAt = gameTime;
	step = 1;
	@overlay = PlanetOverlay(ActiveTab, home);
}

//Picture for the Workshop page (tests/showcase_order_size.as): the planet opened like a
//player does it, and the dialog next to the build list
Object@ showcaseHome;
double showcaseAt = 0.0;

void startOrderSizeShowcase(Object@ obj) {
	openOverlay(obj);
	@showcaseHome = obj;
	showcaseAt = gameTime + 3.0;
}

void tickShowcase() {
	if(showcaseHome is null || gameTime < showcaseAt)
		return;
	ShipSizeDialog@ shown = openShipSizeDialog(playerEmpire.getDesign("Battleship"), showcaseHome);
	shown.chosenSize = 320;
	shown.position = vec2i(190, 330);
	@showcaseHome = null;
}

//The dialog that has the keyboard focus
ShipSizeDialog@ findDialog() {
	IGuiElement@ elem = getGuiFocus();
	while(elem !is null) {
		BaseGuiElement@ base = cast<BaseGuiElement>(elem);
		if(base !is null && cast<ShipSizeDialog>(base.callback) !is null)
			return cast<ShipSizeDialog>(base.callback);
		@elem = elem.parent;
	}
	return null;
}

//The input dialog that has the keyboard focus
InputDialog@ findInputDialog() {
	IGuiElement@ elem = getGuiFocus();
	while(elem !is null) {
		BaseGuiElement@ base = cast<BaseGuiElement>(elem);
		if(base !is null && cast<InputDialog>(base.callback) !is null)
			return cast<InputDialog>(base.callback);
		@elem = elem.parent;
	}
	return null;
}

FlagshipDrydock@ findDrydockOption(GuiContextMenu@ menu, const string& name, int& index) {
	for(uint i = 0, cnt = menu.list.itemCount; i < cnt; ++i) {
		FlagshipDrydock@ opt = cast<FlagshipDrydock>(menu.list.getItemElement(i));
		if(opt !is null && opt.dsg.name == name) {
			index = i;
			return opt;
		}
	}
	return null;
}

GuiContextMenu@ drydockMenu;

BuildElement@ findShip(const string& name, GuiListbox@& list, int& index) {
	for(uint i = 0, cnt = overlay.construction.shipsList.items.length; i < cnt; ++i) {
		GuiListbox@ box = cast<GuiListbox>(overlay.construction.shipsList.items[i]);
		for(uint n = 0, ncnt = box.itemCount; n < ncnt; ++n) {
			BuildElement@ ele = cast<BuildElement>(box.getItemElement(n));
			if(ele !is null && ele.dsg !is null && ele.dsg.name == name) {
				@list = box;
				index = n;
				return ele;
			}
		}
	}
	return null;
}

recti rowOf(GuiListbox@ list, int index) {
	return recti_area(list.absolutePosition.topLeft + list.getItemOffset(index),
		vec2i(list.size.width, list.lineHeight));
}

void tick(double time) {
	tickShowcase();
	if(!isTestRun || step == 0 || step > 8)
		return;
	Planet@ home = overlay.obj;
	if(gameTime < startAt + 2.0 * step)
		return;

	GuiListbox@ list;
	int index = -1;
	BuildElement@ ele = findShip("Battleship", list, index);
	if(ele is null) {
		testFail("build list has no Battleship");
		step = 99;
		return;
	}
	switch(step) {
		case 1: {
			testCheck(ele.canChooseSize, "flagship row has the size icon");
			GuiListbox@ other;
			int otherIndex = -1;
			BuildElement@ support = findShip("Gunship", other, otherIndex);
			testCheck(support is null || !support.canChooseSize, "support row has no size icon");
		} break;
		case 2: {
			//Same look as the tooltip of the icon
			recti icon = ele.getSizeIconRect(rowOf(list, index));
			@tip = GuiSkinElement(null, recti_area(icon.botRight + vec2i(8, 8), vec2i(400, 100)), SS_Tooltip);
			GuiMarkupText txt(tip, recti_area(vec2i(10, 10), vec2i(380, 20)), locale::TT_ORDER_SIZE);
			tip.size = vec2i(400, txt.size.height + 20);
		} break;
		case 3: {
			tip.remove();
			testCheck(!ele.isOverSizeIcon(list), "mouse is not over the icon");
			vec2i offset = mousePos - ele.getSizeIconRect(rowOf(list, index)).center;
			vec2i pos = overlay.construction.absolutePosition.topLeft;
			vec2i size = overlay.construction.size;
			@overlay.construction.alignment = null;
			overlay.construction.rect = recti_area(pos + offset - overlay.absolutePosition.topLeft, size);
			overlay.construction.updateAbsolutePosition();
			list.updateHover();
			testCheck(ele.isOverSizeIcon(list), "mouse is over the icon");
			list.selected = index;
			list.emitChange();
			@dialog = findDialog();
			if(dialog is null) {
				testFail("click on the icon does not open the size dialog");
				step = 99;
				return;
			}
			testCheck(home.constructionCount == 0, "opening the dialog orders nothing");
			testCheck(dialog.chosenSize == 200 && !dialog.accept.disabled, "dialog starts with the size of the design");
			dialog.chosenSize = 120;
		} break;
		case 4:
			dialog.chosenSize = 5;
			testCheck(dialog.accept.disabled, "size 5 can not be ordered");
			dialog.close(true);
			testCheck(!dialog.closed, "Enter does not close the dialog with a wrong size");
		break;
		case 5:
			dialog.chosenSize = 120;
			testCheck(!dialog.accept.disabled, "size 120 can be ordered");
			dialog.close(true);
			testCheck(dialog.closed, "dialog closes after the order");
		break;
		case 6: {
			//Dry dock menu: every flagship has the size icon at the right end
			@drydockMenu = overlay.construction.openDrydockMenu();
			int optIndex = -1;
			FlagshipDrydock@ opt = findDrydockOption(drydockMenu, "Battleship", optIndex);
			if(opt is null) {
				testFail("dry dock menu has no Battleship");
				step = 99;
				return;
			}
			//The build list was moved under the mouse earlier, so show the menu at a fixed place
			GuiListbox@ menuList = drydockMenu.list;
			menuList.position = vec2i(780, 160);
			menuList.updateAbsolutePosition();
			menuList.updateHover();
			testCheck(!opt.isOverSizeIcon(menuList), "mouse is not over the icon in the dry dock menu");
			//Same look as the tooltip of the icon
			recti icon = opt.getSizeIconRect(rowOf(menuList, optIndex));
			@tip = GuiSkinElement(null, recti_area(vec2i(icon.botRight.x - 300, menuList.absolutePosition.botRight.y + 8), vec2i(300, 100)), SS_Tooltip);
			GuiMarkupText txt(tip, recti_area(vec2i(10, 10), vec2i(280, 20)), locale::TT_ORDER_SIZE);
			tip.size = vec2i(300, txt.size.height + 20);
		} break;
		case 7: {
			tip.remove();
			int optIndex = -1;
			FlagshipDrydock@ opt = findDrydockOption(drydockMenu, "Battleship", optIndex);
			GuiListbox@ menuList = drydockMenu.list;
			vec2i offset = mousePos - opt.getSizeIconRect(rowOf(menuList, optIndex)).center;
			menuList.position = menuList.position + offset;
			menuList.updateAbsolutePosition();
			menuList.updateHover();
			testCheck(opt.isOverSizeIcon(menuList), "mouse is over the icon in the dry dock menu");
			drydockMenu.list.selected = optIndex;
			drydockMenu.list.emitChange();
			@dialog = findDialog();
			if(dialog is null) {
				testFail("click on the icon in the dry dock menu does not open the size dialog");
				step = 99;
				return;
			}
			testCheck(dialog.forceDrydock && dialog.accept.text == locale::DRY_DOCK, "size dialog from the dry dock menu orders a dry dock");
			dialog.chosenSize = 240;
		} break;
		case 8: {
			dialog.close(true);
			InputDialog@ finance = findInputDialog();
			if(finance is null || cast<FinanceDryDock>(finance.callback) is null) {
				testFail("dry dock financing dialog did not open after the size dialog");
			}
			else {
				testCheck(!finance.accept.disabled, "dry dock can be financed");
				finance.close(true);
			}
			overlay.close();
		} break;
	}
	step += 1;
}
