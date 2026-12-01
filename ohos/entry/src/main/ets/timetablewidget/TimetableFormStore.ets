import { formBindingData, formProvider } from '@kit.FormKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

interface WidgetLesson {
  title: string;
  room: string;
  time: string;
}

class WidgetContent {
  date: string = '';
  available: boolean = false;
  title1: string = '';
  info1: string = '';
  title2: string = '';
  info2: string = '';
}

export class TimetableFormStore {
  private directory: string;
  private snapshot: string;

  constructor(filesDir: string) {
    this.directory = filesDir + '/danxi-timetable-widget';
    this.snapshot = this.directory + '/schedule.json';
  }

  readToday(): formBindingData.FormBindingData {
    const today = new Date();
    const month = today.getMonth() + 1;
    const day = today.getDate();
    const date = today.getFullYear().toString() + '-'
      + month.toString().padStart(2, '0') + '-' + day.toString().padStart(2, '0');
    const content = new WidgetContent();
    content.date = month.toString() + '/' + day.toString();
    try {
      const snapshot = JSON.parse(fileIo.readTextSync(this.snapshot)) as Record<string, WidgetLesson[]>;
      const lessons = snapshot[date];
      if (lessons !== undefined) {
        content.available = true;
        if (lessons.length > 0) {
          content.title1 = lessons[0].title;
          content.info1 = this.lessonInfo(lessons[0]);
        }
        if (lessons.length > 1) {
          content.title2 = lessons[1].title;
          content.info2 = this.lessonInfo(lessons[1]);
        }
      }
    } catch (_) {
      // A card added before the timetable loads shows an open-app action.
    }
    return formBindingData.createFormBindingData(JSON.stringify(content));
  }

  async updateSnapshot(data: string): Promise<void> {
    this.ensureDirectory();
    const temporary = this.directory + '/schedule-' + util.generateRandomUUID() + '.tmp';
    try {
      const file = fileIo.openSync(temporary, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
      try {
        const bytes = new util.TextEncoder().encodeInto(data);
        const written = fileIo.writeSync(file.fd, bytes.buffer);
        if (written !== bytes.byteLength) {
          throw new Error('Could not save the timetable snapshot');
        }
      } finally {
        fileIo.closeSync(file);
      }
      fileIo.renameSync(temporary, this.snapshot);
    } catch (_) {
      if (fileIo.accessSync(temporary)) fileIo.unlinkSync(temporary);
      throw new Error('Could not save the timetable snapshot');
    }
    const current = this.readToday();
    const ids = fileIo.listFileSync(this.directory)
      .filter((entry: string) => /^form-\d+$/.test(entry))
      .map((entry: string) => entry.substring(5));
    await Promise.all(ids.map((id: string) => formProvider.updateForm(id, current).catch(() => {})));
  }

  addForm(formId: string): void {
    if (!this.validId(formId)) return;
    this.ensureDirectory();
    const file = fileIo.openSync(this.formMarker(formId), fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
    fileIo.closeSync(file);
  }

  removeForm(formId: string): void {
    if (!this.validId(formId)) return;
    try {
      fileIo.unlinkSync(this.formMarker(formId));
    } catch (_) {
      // Temporary and previously removed forms have no marker.
    }
  }

  private ensureDirectory(): void {
    if (fileIo.accessSync(this.directory)) return;
    try {
      fileIo.mkdirSync(this.directory, true);
    } catch (error) {
      if (!fileIo.accessSync(this.directory)) throw new Error('Could not create timetable widget storage');
    }
  }

  private validId(formId: string): boolean {
    return /^\d+$/.test(formId);
  }

  private formMarker(formId: string): string {
    return this.directory + '/form-' + formId;
  }

  private lessonInfo(lesson: WidgetLesson): string {
    return lesson.room.length > 0 ? lesson.time + ' · ' + lesson.room : lesson.time;
  }
}
