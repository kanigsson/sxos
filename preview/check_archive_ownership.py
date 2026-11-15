#!/usr/bin/env python3
"""Check read-only archive/book observations and rejection of lifetime violations.

Requires the same GNATprove/GNAT versions as prove_core.py. Test sources and
project live in a temporary directory; dependency objects use a separate
subdirectory. Negative cases must fail specifically in ownership checking.
"""
import pathlib
import subprocess
import tempfile

preview = pathlib.Path(__file__).resolve().parent
cases = {
    'scoped': ('''   declare
      Left : constant access constant String := Image_Archives.Text (A);
      Right : constant access constant String := Image_Archives.Text (A);
   begin
      pragma Assert (Left'Length = Right'Length);
   end;
   Image_Archives.Release_Text (A);''', None),
    'release': ('''   declare
      View : constant access constant String := Image_Archives.Text (A);
   begin
      Image_Archives.Release_Text (A);
      pragma Assert (View'First = 1);
   end;''', 'observed'),
    'close': ('''   declare
      View : constant access constant String := Image_Archives.Text (A);
   begin
      Image_Archives.Close (A);
      pragma Assert (View'First = 1);
   end;''', 'observed'),
    'extract': ('''   declare
      View : constant access constant String := Image_Archives.Text (A);
      V : Image_FS.Volume;
      R : Image_Archives.Status;
   begin
      Image_Archives.Extract (V, A, "valid", R);
      pragma Assert (View'First = 1);
   end;''', 'observed'),
    'move': ('''   declare
      View : constant access constant String := Image_Archives.Text (A);
      Owned : Image_Archives.String_Access;
   begin
      Image_Archives.Take_Text (A, Owned);
      pragma Assert (View'First = 1);
   end;''', 'observed'),
    'write': ('''   declare
      View : constant access constant String := Image_Archives.Text (A);
   begin
      if View'Length > 0 then
         View (1) := 'X';
      end if;
   end;''', 'left hand side of assignment must be a variable'),
}
book_cases = {
    name: (body.replace('Image_Archives', 'Image_Books').replace('Release_Text', 'Close'), diagnostic)
    for name, (body, diagnostic) in cases.items() if name in ('scoped', 'close', 'write')
}
book_cases['load'] = ('''   declare
      View : constant access constant String := Image_Books.Text (A);
      V : Image_FS.Volume;
      R : Image_Books.Status;
   begin
      Image_Books.Load (V, A, 1, R);
      pragma Assert (View'First = 1);
   end;''', 'observed')
book_cases['contents'] = ('''   declare
      View : constant access constant String := Image_Books.Contents_Labels (A);
      V : Image_FS.Volume;
   begin
      Image_Books.Load_Contents (V, A);
      pragma Assert (View'First = 1);
   end;''', 'observed')

book_cases['reload_image'] = ('''   declare
      V : Image_FS.Volume;
      R : Image_Books.Status;
   begin
      if Image_Books.Image_Size (A) > 0 then
         declare
            View : constant access constant String := Image_Books.Image (A);
         begin
            Image_Books.Load_Image (V, A, 1, 1, R);
            pragma Assert (View'Length > 0);
         end;
      end if;
   end;''', 'observed')


def run_cases(group, owner_type, precondition, tests):
    with tempfile.TemporaryDirectory(prefix='sxos-ownership-') as directory:
        work = pathlib.Path(directory)
        project = str(preview / 'preview.gpr').replace('"', '""')
        (work / 'check.gpr').write_text(f'''with "{project}";
project Check is
   for Source_Dirs use (".");
   for Object_Dir use "obj";
   package Compiler is
      for Default_Switches ("Ada") use ("-gnat2022", "-gnata");
   end Compiler;
end Check;
''')
        for name, (body, diagnostic) in tests.items():
            unit = group + '_' + name
            source = work / (unit + '.adb')
            source.write_text(f'''with Image_Archives;
with Image_Books;
with Image_FS;
procedure {unit} (A : in out {owner_type})
  with SPARK_Mode => On, Pre => {precondition}
is
begin
{body}
end {unit};
''')
            result = subprocess.run([
                'gnatprove', '-P', str(work / 'check.gpr'), '-u', source.name,
                '--mode=flow', '--warnings=error', '--checks-as-errors=on', '-j8',
                '--subdirs=spark-archive-ownership',
            ], cwd=work, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if diagnostic is None:
                passed = result.returncode == 0
            else:
                passed = result.returncode != 0 and diagnostic in result.stdout.lower()
            if not passed:
                raise SystemExit(f'{unit}: unexpected result\n{result.stdout}')
            print(f'{unit}: ' + ('accepted' if diagnostic is None else 'rejected as expected'))


run_cases('archive', 'Image_Archives.Archive', 'Image_Archives.Has_Text (A)', cases)
run_cases('book', 'Image_Books.Book', 'Image_Books.Text_Last (A) > 0', book_cases)
