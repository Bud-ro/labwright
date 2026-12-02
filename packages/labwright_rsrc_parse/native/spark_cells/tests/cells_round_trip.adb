with Ada.Calendar;
with Ada.Command_Line;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with Lw;
with Lw.Cells;
with Lw.Images;
with Lw.Images.Reader;

procedure Cells_Round_Trip is

   use type Ada.Calendar.Time;
   use type Ada.Directories.File_Size;
   use type Lw.Images.Status;
   use type Lw.I64;
   use type Lw.U8;

   type Bytes_Access is access Lw.Bytes;
   type Store_Access is access Lw.Cells.Store;
   type Words_Access is access Lw.Words;

   Cells_Per_Byte_Divisor : constant := 2;
   Spare_Cells : constant := 64;
   Words_Per_Byte_Divisor : constant := 20;
   Spare_Words : constant := 8;

   Limit : constant Natural :=
     (if Ada.Command_Line.Argument_Count >= 2 then Natural'Value (Ada.Command_Line.Argument (2)) else 500);

   Counts : array (Lw.Images.Status) of Natural := [others => 0];
   Skipped : Natural := 0;
   Seen : Natural := 0;
   Shown : Natural := 0;
   Max_Shown : constant := 10;
   Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;

   function Load (Path : String) return Bytes_Access is
      use Ada.Streams.Stream_IO;
      F : File_Type;
      Size : constant Lw.Offset := Lw.Offset (Ada.Directories.Size (Path));
      Data : constant Bytes_Access := new Lw.Bytes (0 .. Size - 1);
   begin
      Open (F, In_File, Path);
      Lw.Bytes'Read (Stream (F), Data.all);
      Close (F);
      return Data;
   end Load;

   function Is_Container (File : Lw.Bytes) return Boolean is
     (File'Length >= Lw.Images.Header_Size
      and then (for all T in Lw.Images.Magic'Range => File (T) = Lw.Images.Magic (T)));

   procedure Try (Path : String) is
      File : constant Bytes_Access := Load (Path);
      Length : constant Lw.Offset := File'Length;
      S : constant Store_Access :=
        new Lw.Cells.Store (0 .. Length / Cells_Per_Byte_Divisor + Spare_Cells - 1);
      Pool : constant Bytes_Access := new Lw.Bytes (0 .. Length);
      Order : constant Words_Access := new Lw.Words (0 .. Length / Words_Per_Byte_Divisor + Spare_Words);
      Sec_Rels : constant Words_Access := new Lw.Words (Order'Range);
      Name_Offsets : constant Words_Access := new Lw.Words (Order'Range);
      Scratch : constant Bytes_Access := new Lw.Bytes (0 .. Length - 1);
      Cell_Count : Lw.Offset;
      Byte_Count : Lw.Offset;
      Root : Lw.Position;
      Result : Lw.Images.Status;
   begin
      if not Is_Container (File.all) then
         Skipped := Skipped + 1;
         return;
      end if;
      Lw.Images.Reader.Parse
        (File.all,
         S.all,
         Cell_Count,
         Pool.all,
         Byte_Count,
         Order.all,
         Sec_Rels.all,
         Name_Offsets.all,
         Scratch.all,
         Root,
         Result);
      Counts (Result) := Counts (Result) + 1;
      Seen := Seen + 1;
      if Result /= Lw.Images.Ok and then Shown < Max_Shown then
         Shown := Shown + 1;
         Ada.Text_IO.Put_Line (Lw.Images.Status'Image (Result) & " " & Path);
      end if;
   end Try;

   List : Ada.Text_IO.File_Type;

begin
   Ada.Text_IO.Open (List, Ada.Text_IO.In_File, Ada.Command_Line.Argument (1));
   while Seen < Limit and then not Ada.Text_IO.End_Of_File (List) loop
      declare
         Path : constant String := Ada.Text_IO.Get_Line (List);
      begin
         if Ada.Directories.Size (Path) > 0 then
            Try (Path);
         else
            Skipped := Skipped + 1;
         end if;
      end;
   end loop;
   Ada.Text_IO.Close (List);
   Ada.Text_IO.Put_Line ("containers" & Seen'Image & " skipped (not RSRC)" & Skipped'Image);
   for Status in Counts'Range loop
      Ada.Text_IO.Put_Line (Lw.Images.Status'Image (Status) & Counts (Status)'Image);
   end loop;
   Ada.Text_IO.Put_Line ("seconds" & Duration'Image (Ada.Calendar.Clock - Started));
end Cells_Round_Trip;
