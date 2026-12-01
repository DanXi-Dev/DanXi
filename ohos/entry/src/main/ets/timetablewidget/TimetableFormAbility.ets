import { Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { TimetableFormStore } from './TimetableFormStore';

export default class TimetableFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const store = this.store();
    const formId = want.parameters?.[formInfo.FormParam.IDENTITY_KEY] as string | undefined;
    const temporary = want.parameters?.[formInfo.FormParam.TEMPORARY_KEY] === true;
    if (formId !== undefined && !temporary) store.addForm(formId);
    return store.readToday();
  }

  onCastToNormalForm(formId: string): void {
    this.store().addForm(formId);
    this.onUpdateForm(formId);
  }

  onUpdateForm(formId: string): void {
    formProvider.updateForm(formId, this.store().readToday()).catch(() => {});
  }

  onRemoveForm(formId: string): void {
    this.store().removeForm(formId);
  }

  private store(): TimetableFormStore {
    return new TimetableFormStore(this.context.getApplicationContext().filesDir);
  }
}
