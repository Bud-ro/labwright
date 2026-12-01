with Ada.Characters.Handling;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Unchecked_Deallocation;
with Interfaces.C;
with System;

with Lw.Container;
with Lw.Octets;

package body Corpus is

   use type Ada.Directories.File_Kind;
   use type Interfaces.C.unsigned_long;

   procedure Release is new Ada.Unchecked_Deallocation (Bytes, Bytes_Access);

   procedure Free (Item : in out Bytes_Access) is
   begin
      Release (Item);
   end Free;

   function Crc32 (Crc : Interfaces.C.unsigned_long; Data : System.Address; Length : Interfaces.C.unsigned)
      return Interfaces.C.unsigned_long
   with Import, Convention => C, External_Name => "crc32";

   Vi_Extension : constant String := ".vi";
   Control_Extension : constant String := ".ctl";
   Malleable_Extension : constant String := ".vim";
   Template_Extension : constant String := ".vit";
   Control_Template_Extension : constant String := ".ctt";
   Library_Extension : constant String := ".llb";
   Menu_Extension : constant String := ".mnu";
   Png_Extension : constant String := ".png";

   Png_Signature : constant Bytes (0 .. 7) := [16#89#, 16#50#, 16#4e#, 16#47#, 16#0d#, 16#0a#, 16#1a#, 16#0a#];
   Rsrc_Magic : constant Bytes (0 .. Container.Magic_Length - 1) := [16#52#, 16#53#, 16#52#, 16#43#, 16#0d#, 16#0a#];
   Snippet_Chunk : constant Bytes (0 .. 3) :=
     [Character'Pos ('n'), Character'Pos ('i'), Character'Pos ('V'), Character'Pos ('I')];
   End_Chunk : constant Bytes (0 .. 3) :=
     [Character'Pos ('I'), Character'Pos ('E'), Character'Pos ('N'), Character'Pos ('D')];

   Chunk_Type_At : constant := 4;
   Chunk_Data_At : constant := 8;
   Chunk_Crc_Size : constant := 4;
   Chunk_Overhead : constant := Chunk_Data_At + Chunk_Crc_Size;

   function Ends_With (Path : String; Extension : String) return Boolean is
     (Path'Length >= Extension'Length
      and then
        Ada.Characters.Handling.To_Lower (Path (Path'Last - Extension'Length + 1 .. Path'Last)) = Extension);

   function Has_Vi_Extension (Path : String) return Boolean is
     (Ends_With (Path, Vi_Extension)
      or else Ends_With (Path, Control_Extension)
      or else Ends_With (Path, Malleable_Extension)
      or else Ends_With (Path, Template_Extension)
      or else Ends_With (Path, Control_Template_Extension)
      or else Ends_With (Path, Library_Extension)
      or else Ends_With (Path, Menu_Extension));

   function Is_Png (Data : Bytes) return Boolean is
     (Data'Length >= Png_Signature'Length and then Data (0 .. Png_Signature'Last) = Png_Signature);

   function Snippet_Vi (Png : Bytes) return Span is
      None_Found : constant Span := (Found => False, First => 0, Last => -1);
      I          : Offset := Png_Signature'Length;
      Data_Start : Offset;
      Crc_At     : Offset;
   begin
      if not Is_Png (Png) then
         return None_Found;
      end if;
      while I + Chunk_Overhead <= Png'Length loop
         Data_Start := I + Chunk_Data_At;
         Crc_At := Data_Start + Offset (Octets.Be32 (Png, I));
         if Crc_At + Chunk_Crc_Size > Png'Length then
            return None_Found;
         end if;
         if Png (I + Chunk_Type_At .. Data_Start - 1) = Snippet_Chunk then
            if U32
                 (Crc32
                    (0, Png (I + Chunk_Type_At)'Address, Interfaces.C.unsigned (Crc_At - I - Chunk_Type_At)))
              /= Octets.Be32 (Png, Crc_At)
              or else Crc_At - Data_Start < Rsrc_Magic'Length
              or else Png (Data_Start .. Data_Start + Rsrc_Magic'Length - 1) /= Rsrc_Magic
            then
               return None_Found;
            end if;
            return (Found => True, First => Data_Start, Last => Crc_At - 1);
         end if;
         exit when Png (I + Chunk_Type_At .. Data_Start - 1) = End_Chunk;
         I := Crc_At + Chunk_Crc_Size;
      end loop;
      return None_Found;
   end Snippet_Vi;

   function Read (Path : String) return Bytes_Access is
      use Ada.Streams;
      File   : Stream_IO.File_Type;
      Result : Bytes_Access;
      Size   : Offset;
   begin
      Stream_IO.Open (File, Stream_IO.In_File, Path);
      Size := Offset (Stream_IO.Size (File));
      Result := new Bytes (0 .. Size - 1);
      if Size /= 0 then
         declare
            Buffer : Stream_Element_Array (1 .. Stream_Element_Offset (Size))
            with Import, Address => Result.all'Address;
            Last   : Stream_Element_Offset;
         begin
            Stream_IO.Read (File, Buffer, Last);
            if Last /= Buffer'Last then
               raise Program_Error with "short read of " & Path;
            end if;
         end;
      end if;
      Stream_IO.Close (File);
      return Result;
   end Read;

   function Read_Vi (Path : String) return Bytes_Access is
      Whole : Bytes_Access := Read (Path);
      Found : constant Span := Snippet_Vi (Whole.all);
      Inner : Bytes_Access;
   begin
      if not Found.Found then
         return Whole;
      end if;
      Inner := new Bytes (0 .. Found.Last - Found.First);
      for I in Inner'Range loop
         Inner (I) := Whole (Found.First + I);
      end loop;
      Free (Whole);
      return Inner;
   end Read_Vi;

   procedure Collect (Directory : String; Snippets : Boolean; Paths : in out Path_Vectors.Vector) is
      use Ada.Directories;
      Search : Search_Type;
      Item   : Directory_Entry_Type;
   begin
      Start_Search (Search, Directory, "", [Ordinary_File | Ada.Directories.Directory => True, others => False]);
      while More_Entries (Search) loop
         Get_Next_Entry (Search, Item);
         declare
            Name : constant String := Simple_Name (Item);
            Path : constant String := Directory & "/" & Name;
         begin
            if Kind (Item) = Ada.Directories.Directory then
               if Name /= "." and then Name /= ".." then
                  Collect (Path, Snippets, Paths);
               end if;
            elsif Has_Vi_Extension (Name) then
               Paths.Append (Path);
            elsif Snippets and then Ends_With (Name, Png_Extension) then
               declare
                  Whole : Bytes_Access := Read (Path);
                  Found : constant Boolean := Snippet_Vi (Whole.all).Found;
               begin
                  Free (Whole);
                  if Found then
                     Paths.Append (Path);
                  end if;
               end;
            end if;
         end;
      end loop;
      End_Search (Search);
   end Collect;

   package Path_Sorting is new Path_Vectors.Generic_Sorting;

   function List (Root : String; Snippets : Boolean) return Path_Vectors.Vector is
      Paths : Path_Vectors.Vector;
   begin
      Collect (Root, Snippets, Paths);
      Path_Sorting.Sort (Paths);
      return Paths;
   end List;

end Corpus;
