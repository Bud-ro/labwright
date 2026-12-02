with Ada.Command_Line;
with Ada.Containers.Vectors;
with Ada.Execution_Time;
with Ada.Real_Time;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Corpus_Images;
with Lw;
with Lw.Cells;
with Lw.Heaps;
with Lw.Images;
with Lw.Images.Reader;
with Lw.Images.Writer;

procedure Cells_Bench is

   use type Ada.Execution_Time.CPU_Time;
   use type Ada.Real_Time.Time;
   use type Ada.Real_Time.Time_Span;
   use type Lw.Images.Status;
   use type Lw.I64;
   use type Lw.Bytes;
   use Corpus_Images;

   type Stage is (Inflate, Decode, Records, Parse, Emit);

   type Store_Access is access Lw.Cells.Store;
   type Words_Access is access Lw.Words;

   procedure Free is new Ada.Unchecked_Deallocation (Lw.Cells.Store, Store_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Lw.Words, Words_Access);

   package Image_Vectors is new Ada.Containers.Vectors (Positive, Bytes_Access);

   Cells_Per_Byte_Divisor : constant := 2;
   Spare_Cells : constant := 64;
   Words_Per_Byte_Divisor : constant := 20;
   Spare_Words : constant := 8;
   Default_Passes : constant := 2;
   Bytes_Per_Megabyte : constant := 1.0E6;

   type Document is record
      S            : Store_Access;
      Kids         : Store_Access;
      Pool         : Bytes_Access;
      Order        : Words_Access;
      Sec_Rels     : Words_Access;
      Name_Offsets : Words_Access;
      Scratch      : Bytes_Access;
      Cell_Count   : Lw.Offset := 0;
      Byte_Count   : Lw.Offset := 0;
      Root         : Lw.Position := 0;
      Result       : Lw.Images.Status := Lw.Images.Malformed;
   end record;

   Retried : Natural := 0;

   procedure Release (D : in out Document) is
   begin
      Free (D.S);
      Free (D.Kids);
      Free (D.Pool);
      Free (D.Order);
      Free (D.Sec_Rels);
      Free (D.Name_Offsets);
      Free (D.Scratch);
   end Release;

   procedure Parse_Image (File : Lw.Bytes; D : out Document; Which : Stage := Parse) is
      Length : constant Lw.Offset := File'Length;
      Decoded : Boolean;
      Cells : Lw.Offset := Length / Cells_Per_Byte_Divisor + Spare_Cells;
      Counts : Lw.Heaps.Tally := Lw.Heaps.Empty_Tally;
   begin
      for Attempt in 1 .. 2 loop
         D.S := new Lw.Cells.Store (0 .. Cells - 1);
         D.Kids := new Lw.Cells.Store (0 .. Cells - 1);
         D.Pool := new Lw.Bytes (0 .. Length);
         D.Order := new Lw.Words (0 .. Length / Words_Per_Byte_Divisor + Spare_Words);
         D.Sec_Rels := new Lw.Words (D.Order'Range);
         D.Name_Offsets := new Lw.Words (D.Order'Range);
         if Which in Decode | Records then
            Lw.Images.Reader.Decode
              (File,
               D.S.all,
               D.Cell_Count,
               D.Pool.all,
               D.Byte_Count,
               D.Order.all,
               D.Sec_Rels.all,
               D.Name_Offsets.all,
               D.Kids.all,
               Counts,
               Which = Records,
               D.Root,
               Decoded);
            D.Result := (if Decoded then Lw.Images.Ok else Lw.Images.Malformed);
         else
            D.Scratch := new Lw.Bytes (0 .. Length - 1);
            Lw.Images.Reader.Parse
              (File,
               D.S.all,
               D.Cell_Count,
               D.Pool.all,
               D.Byte_Count,
               D.Order.all,
               D.Sec_Rels.all,
               D.Name_Offsets.all,
               D.Kids.all,
               Counts,
               D.Scratch.all,
               D.Root,
               D.Result);
         end if;
         exit when D.Result /= Lw.Images.Malformed or else Attempt = 2;
         Release (D);
         Retried := Retried + 1;
         Cells := 2 * Length + Spare_Cells;
      end loop;
   end Parse_Image;

   function Ends_With (Path : String; Suffix : String) return Boolean is
     (Path'Length >= Suffix'Length
      and then
        (for all I in 1 .. Suffix'Length =>
           (if Path (Path'Last - Suffix'Length + I) in 'A' .. 'Z'
            then Character'Val (Character'Pos (Path (Path'Last - Suffix'Length + I)) + 32)
            else Path (Path'Last - Suffix'Length + I))
           = Suffix (I)));

   function Is_Bench_File (Path : String) return Boolean is
     (Ends_With (Path, ".vi")
      or else Ends_With (Path, ".ctl")
      or else Ends_With (Path, ".vim")
      or else Ends_With (Path, ".vit")
      or else Ends_With (Path, ".ctt"));

   function Selected return Stage is
     (if Ada.Command_Line.Argument_Count >= 2 then Stage'Value (Ada.Command_Line.Argument (2)) else Inflate);

   Passes : constant Positive :=
     (if Ada.Command_Line.Argument_Count >= 3 then Positive'Value (Ada.Command_Line.Argument (3)) else Default_Passes);

   Files : Image_Vectors.Vector;
   Images : Image_Vectors.Vector;
   Total : Lw.Offset := 0;
   Inflated_Total : Lw.Offset := 0;
   List : Ada.Text_IO.File_Type;

   procedure Run (Which : Stage; Pass : Positive) is
      Spent : Ada.Real_Time.Time_Span := Ada.Real_Time.Time_Span_Zero;
      Spent_Wall : Ada.Real_Time.Time_Span := Ada.Real_Time.Time_Span_Zero;
      Failures : Natural := 0;
      Cpu_Start : Ada.Execution_Time.CPU_Time;
      Wall_Start : Ada.Real_Time.Time;

      procedure Start is
      begin
         Wall_Start := Ada.Real_Time.Clock;
         Cpu_Start := Ada.Execution_Time.Clock;
      end Start;

      procedure Stop is
      begin
         Spent := Spent + (Ada.Execution_Time.Clock - Cpu_Start);
         Spent_Wall := Spent_Wall + (Ada.Real_Time.Clock - Wall_Start);
      end Stop;
   begin
      for K in Files.First_Index .. Files.Last_Index loop
         case Which is
            when Inflate =>
               declare
                  Image : Bytes_Access;
               begin
                  Start;
                  if Is_Container (Files (K).all) then
                     Image := Corpus_Images.Inflate (Files (K).all);
                  end if;
                  Free (Image);
                  Stop;
               end;
            when Decode | Records | Parse =>
               declare
                  D : Document;
               begin
                  Start;
                  if Images (K) /= null then
                     Parse_Image (Images (K).all, D, Which);
                  end if;
                  Release (D);
                  Stop;
                  if D.Result /= Lw.Images.Ok then
                     Failures := Failures + 1;
                  end if;
               end;
            when Emit =>
               declare
                  D : Document;
                  B : Bytes_Access;
                  Emitted : Lw.Images.Status := Lw.Images.Malformed;
               begin
                  if Images (K) /= null then
                     Parse_Image (Images (K).all, D);
                  end if;
                  if D.Result = Lw.Images.Ok then
                     Start;
                     B := new Lw.Bytes (0 .. Images (K).all'Length - 1);
                     Lw.Images.Writer.Emit
                       (D.S (0 .. D.Cell_Count - 1),
                        D.Pool (0 .. D.Byte_Count - 1),
                        D.Root,
                        B.all,
                        D.Sec_Rels.all,
                        D.Name_Offsets.all,
                        Emitted);
                     Stop;
                     if Emitted /= Lw.Images.Ok or else B.all /= Images (K).all then
                        Emitted := Lw.Images.Not_Reproduced;
                     end if;
                     Start;
                     Free (B);
                     Stop;
                  end if;
                  Release (D);
                  if Emitted /= Lw.Images.Ok then
                     Failures := Failures + 1;
                  end if;
               end;
         end case;
      end loop;
      declare
         Seconds : constant Duration := Ada.Real_Time.To_Duration (Spent);
         Wall : constant Duration := Ada.Real_Time.To_Duration (Spent_Wall);
      begin
         Ada.Text_IO.Put_Line
           ("pass=" & Pass'Image & " stage=" & Which'Image & " cpu_seconds=" & Seconds'Image & " wall_seconds="
            & Wall'Image & " stored_mb_per_cpu_s="
            & Integer'Image (Integer (Float (Total) / Bytes_Per_Megabyte / Float (Seconds))) & " failures="
            & Failures'Image);
      end;
   end Run;

begin
   Ada.Text_IO.Open (List, Ada.Text_IO.In_File, Ada.Command_Line.Argument (1));
   while not Ada.Text_IO.End_Of_File (List) loop
      declare
         Path : constant String := Ada.Text_IO.Get_Line (List);
         File : Bytes_Access;
         Payload : Bytes_Access;
      begin
         if Is_Bench_File (Path) then
            File := Load (Path);
            Payload := Snippet_Payload (File.all);
            if Payload /= null then
               Free (File);
               File := Payload;
            end if;
            Files.Append (File);
            Total := Total + File'Length;
         end if;
      end;
   end loop;
   Ada.Text_IO.Close (List);
   if Selected /= Inflate then
      for File of Files loop
         if Is_Container (File.all) then
            Images.Append (Corpus_Images.Inflate (File.all));
            Inflated_Total := Inflated_Total + Images.Last_Element'Length;
         else
            Images.Append (null);
         end if;
      end loop;
   end if;
   Ada.Text_IO.Put_Line
     ("files=" & Files.Length'Image & " bytes=" & Total'Image & " inflated_bytes=" & Inflated_Total'Image
      & " not_inflated=" & Not_Inflated'Image);
   for Pass in 1 .. Passes loop
      Run (Selected, Pass);
   end loop;
   Ada.Text_IO.Put_Line ("retried with more cells" & Retried'Image);
end Cells_Bench;
