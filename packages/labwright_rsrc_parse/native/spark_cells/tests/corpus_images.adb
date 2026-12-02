with Ada.Directories;
with Ada.Streams.Stream_IO;
with Interfaces.C;
with System;
with Lw.Descriptors;
with Lw.Images;

package body Corpus_Images is

   use type Lw.I64;
   use type Lw.U8;
   use type Lw.Bytes;
   use type Interfaces.C.size_t;
   use type Interfaces.C.int;

   function Alloc_Decompressor return System.Address with
     Import, Convention => C, External_Name => "libdeflate_alloc_decompressor";

   function Zlib_Decompress_Ex
     (D          : System.Address;
      Input      : System.Address;
      In_Bytes   : Interfaces.C.size_t;
      Output     : System.Address;
      Out_Avail  : Interfaces.C.size_t;
      Actual_In  : out Interfaces.C.size_t;
      Actual_Out : out Interfaces.C.size_t) return Interfaces.C.int
   with Import, Convention => C, External_Name => "libdeflate_zlib_decompress_ex";

   Decompressor : constant System.Address := Alloc_Decompressor;

   Header_Size : constant := Lw.Images.Header_Size;
   Word_Size : constant := Lw.Images.Word_Size;
   Declared_Length : constant := 4;
   Zlib_Method_And_Window : constant := 16#78#;
   Max_Inflated : constant := 64 * 2 ** 20;
   Max_Expansion : constant := 1032;
   Png_Signature : constant Lw.Bytes := [16#89#, 16#50#, 16#4e#, 16#47#, 16#0d#, 16#0a#, 16#1a#, 16#0a#];
   Png_Chunk_Overhead : constant := 12;
   Png_Length_Size : constant := 4;
   Png_Kind_Size : constant := 4;
   Png_Crc_Size : constant := 4;
   Vi_Chunk : constant String := "niVI";
   End_Chunk : constant String := "IEND";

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
     (File'Length >= Header_Size and then (for all T in Lw.Images.Magic'Range => File (T) = Lw.Images.Magic (T)));

   function Word (File : Lw.Byte_Array; At_Offset : Lw.Offset) return Lw.Offset is
     (Lw.Offset (File (At_Offset)) * 2 ** 24 + Lw.Offset (File (At_Offset + 1)) * 2 ** 16
      + Lw.Offset (File (At_Offset + 2)) * 2 ** 8 + Lw.Offset (File (At_Offset + 3)));

   procedure Set_Word (File : in out Lw.Bytes; At_Offset : Lw.Offset; Value : Lw.Offset) is
   begin
      for T in Lw.Offset range 0 .. Word_Size - 1 loop
         File (At_Offset + T) := Lw.U8 ((Value / 2 ** Natural (8 * (Word_Size - 1 - T))) mod 2 ** 8);
      end loop;
   end Set_Word;

   function Rebased (Data : Lw.Byte_Array) return Bytes_Access is
      Copy : constant Bytes_Access := new Lw.Bytes (0 .. Data'Length - 1);
   begin
      for I in Copy'Range loop
         Copy (I) := Data (Data'First + I);
      end loop;
      return Copy;
   end Rebased;

   function Sections_Of (File : Lw.Bytes) return Section_Vectors.Vector is
      Info : constant Lw.Offset := Word (File, Lw.Images.Info_Offset_At);
      List_At : constant Lw.Offset := Info + Word (File, Info + Lw.Images.Block_List_Rel_At);
      Found : Section_Vectors.Vector;
   begin
      for Bk in 0 .. Word (File, List_At) loop
         declare
            Entry_At : constant Lw.Offset := List_At + Word_Size + Lw.Images.Entry_Size * Bk;
            Desc_Base : constant Lw.Offset := List_At + Word (File, Entry_At + Lw.Images.Entry_Rel_At);
         begin
            for I in 0 .. Word (File, Entry_At + Lw.Images.Entry_Count_At) loop
               declare
                  Desc_At : constant Lw.Offset := Desc_Base + Lw.Descriptors.Descriptor_Size * I;
                  Sec_At : constant Lw.Offset :=
                    Header_Size + Word (File, Desc_At + Lw.Descriptors.Word_At (Lw.Descriptors.Sec_Rel_Word));
               begin
                  Found.Append
                    (Section_Entry'
                       (Tag => Word (File, Entry_At), Desc_At => Desc_At, Sec_At => Sec_At, Length => Word (File, Sec_At)));
               end;
            end loop;
         end;
      end loop;
      return Found;
   end Sections_Of;

   function Data_End (File : Lw.Bytes) return Lw.Offset is
      Last : Lw.Offset := Header_Size;
   begin
      for E of Sections_Of (File) loop
         Last := Lw.Offset'Max (Last, E.Sec_At + Word_Size + E.Length);
      end loop;
      return Last;
   end Data_End;

   function Pad (X : Lw.Offset) return Lw.Offset is
     ((Lw.Images.Alignment - X mod Lw.Images.Alignment) mod Lw.Images.Alignment);

   type Copy_Positions is array (1 .. 2) of Lw.Offset;

   function Sec_At_Less (X, Y : Section_Entry) return Boolean is (X.Sec_At < Y.Sec_At);

   package Section_Sorting is new Section_Vectors.Generic_Sorting (Sec_At_Less);

   function Declared_Of (File : Lw.Bytes; From : Lw.Offset; Length : Lw.Offset) return Lw.Optional_Offset is
      Declared : Lw.Offset;
   begin
      if Length <= Declared_Length or else File (From + Declared_Length) /= Zlib_Method_And_Window then
         return Lw.None;
      end if;
      Declared := Word (File, From);
      if Declared > Max_Inflated or else Declared / Max_Expansion > Length - Declared_Length then
         return Lw.None;
      end if;
      return Declared;
   end Declared_Of;

   function Inflate_Into
     (File : Lw.Bytes; From : Lw.Offset; Length : Lw.Offset; Target : in out Lw.Bytes; At_Offset : Lw.Offset;
      Declared : Lw.Offset) return Boolean
   is
      Actual_In : Interfaces.C.size_t;
      Actual_Out : Interfaces.C.size_t;
      Status : constant Interfaces.C.int :=
        Zlib_Decompress_Ex
          (Decompressor,
           File (From + Declared_Length)'Address,
           Interfaces.C.size_t (Length - Declared_Length),
           Target (At_Offset)'Address,
           Interfaces.C.size_t (Declared),
           Actual_In,
           Actual_Out);
   begin
      return
        Status = 0
        and then Actual_Out = Interfaces.C.size_t (Declared)
        and then Actual_In = Interfaces.C.size_t (Length - Declared_Length);
   end Inflate_Into;

   function Inflate (File : Lw.Bytes) return Bytes_Access is
      Info : constant Lw.Offset := Word (File, Lw.Images.Info_Offset_At);
      Ordered : Section_Vectors.Vector := Sections_Of (File);
      Expected : Lw.Offset := Header_Size;
   begin
      if File (Info .. Info + Header_Size - 1) /= File (0 .. Header_Size - 1) then
         Not_Inflated := Not_Inflated + 1;
         return new Lw.Bytes'(File);
      end if;
      Section_Sorting.Sort (Ordered);
      for E of Ordered loop
         if E.Sec_At /= Expected then
            Not_Inflated := Not_Inflated + 1;
            return new Lw.Bytes'(File);
         end if;
         Expected := E.Sec_At + Word_Size + E.Length;
         Expected := Expected + Pad (Expected);
      end loop;
      if Expected /= Info then
         Not_Inflated := Not_Inflated + 1;
         return new Lw.Bytes'(File);
      end if;
      declare
         Count : constant Natural := Natural (Ordered.Length);
         Kept : array (1 .. Count) of Boolean := [others => False];
         Declared : array (1 .. Count) of Lw.Optional_Offset;
         Rel : array (1 .. Count) of Lw.Offset;
         New_Info : Lw.Offset;
         Out_Bytes : Bytes_Access;
         Failed : Boolean;
         Pos : Lw.Offset;
      begin
         loop
            New_Info := Header_Size;
            for I in 1 .. Count loop
               Declared (I) :=
                 (if Kept (I) then Lw.None else Declared_Of (File, Ordered (I).Sec_At + Word_Size, Ordered (I).Length));
               Rel (I) := New_Info - Header_Size;
               New_Info :=
                 New_Info + Word_Size + (if Declared (I) = Lw.None then Ordered (I).Length else Declared (I));
               New_Info := New_Info + Pad (New_Info);
            end loop;
            Out_Bytes := new Lw.Bytes (0 .. New_Info + File'Length - Info - 1);
            Out_Bytes (0 .. Header_Size - 1) := File (0 .. Header_Size - 1);
            Failed := False;
            Pos := Header_Size;
            for I in 1 .. Count loop
               declare
                  From : constant Lw.Offset := Ordered (I).Sec_At + Word_Size;
                  Length : constant Lw.Offset := Ordered (I).Length;
                  Body_Length : constant Lw.Offset := (if Declared (I) = Lw.None then Length else Declared (I));
               begin
                  Set_Word (Out_Bytes.all, Pos, Body_Length);
                  Pos := Pos + Word_Size;
                  if Declared (I) = Lw.None then
                     Out_Bytes (Pos .. Pos + Length - 1) := File (From .. From + Length - 1);
                  elsif not Inflate_Into (File, From, Length, Out_Bytes.all, Pos, Body_Length) then
                     Kept (I) := True;
                     Failed := True;
                  end if;
                  Pos := Pos + Body_Length;
                  Out_Bytes (Pos .. Pos + Pad (Pos) - 1) := [others => 0];
                  Pos := Pos + Pad (Pos);
               end;
            end loop;
            exit when not Failed;
            Free (Out_Bytes);
         end loop;
         Out_Bytes (New_Info .. Out_Bytes'Last) := File (Info .. File'Last);
         for Copy_At of Copy_Positions'[0, New_Info] loop
            Set_Word (Out_Bytes.all, Copy_At + Lw.Images.Info_Offset_At, New_Info);
            Set_Word (Out_Bytes.all, Copy_At + Lw.Images.Data_Size_At, New_Info - Header_Size);
         end loop;
         for I in 1 .. Count loop
            Set_Word
              (Out_Bytes.all,
               New_Info + Ordered (I).Desc_At - Info + Lw.Descriptors.Word_At (Lw.Descriptors.Sec_Rel_Word),
               Rel (I));
         end loop;
         return Out_Bytes;
      end;
   end Inflate;

   function To_Text (Data : Lw.Byte_Array) return String is
      Text : String (1 .. Natural (Data'Length));
   begin
      for I in Text'Range loop
         Text (I) := Character'Val (Data (Data'First + Lw.Offset (I - 1)));
      end loop;
      return Text;
   end To_Text;

   function Snippet_Payload (File : Lw.Bytes) return Bytes_Access is
      At_Offset : Lw.Offset := Png_Signature'Length;
   begin
      if File'Length < Png_Signature'Length or else File (0 .. Png_Signature'Length - 1) /= Png_Signature then
         return null;
      end if;
      while At_Offset + Png_Chunk_Overhead <= File'Length loop
         declare
            Length : constant Lw.Offset := Word (File, At_Offset);
            Kind_Text : constant String :=
              To_Text (File (At_Offset + Png_Length_Size .. At_Offset + Png_Length_Size + Png_Kind_Size - 1));
            Data_At : constant Lw.Offset := At_Offset + Png_Length_Size + Png_Kind_Size;
         begin
            if Data_At + Length + Png_Crc_Size > File'Length then
               return null;
            end if;
            if Kind_Text = Vi_Chunk then
               declare
                  Payload : Bytes_Access := Rebased (File (Data_At .. Data_At + Length - 1));
               begin
                  if Is_Container (Payload.all) then
                     return Payload;
                  end if;
                  Free (Payload);
                  return null;
               end;
            end if;
            exit when Kind_Text = End_Chunk;
            At_Offset := Data_At + Length + Png_Crc_Size;
         end;
      end loop;
      return null;
   end Snippet_Payload;

end Corpus_Images;
