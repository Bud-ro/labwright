with Ada.Containers.Vectors;
with Ada.Unchecked_Deallocation;
with Lw;

package Corpus_Images is

   type Bytes_Access is access Lw.Bytes;

   procedure Free is new Ada.Unchecked_Deallocation (Lw.Bytes, Bytes_Access);

   Not_Inflated : Natural := 0;

   function Load (Path : String) return Bytes_Access;

   function Is_Container (File : Lw.Bytes) return Boolean;

   function Word (File : Lw.Byte_Array; At_Offset : Lw.Offset) return Lw.Offset;

   procedure Set_Word (File : in out Lw.Bytes; At_Offset : Lw.Offset; Value : Lw.Offset);

   function Rebased (Data : Lw.Byte_Array) return Bytes_Access;

   type Section_Entry is record
      Tag     : Lw.Offset;
      Desc_At : Lw.Offset;
      Sec_At  : Lw.Offset;
      Length  : Lw.Offset;
   end record;

   package Section_Vectors is new Ada.Containers.Vectors (Positive, Section_Entry);

   function Sections_Of (File : Lw.Bytes) return Section_Vectors.Vector;

   function Data_End (File : Lw.Bytes) return Lw.Offset;

   function Pad (X : Lw.Offset) return Lw.Offset;

   function Inflate (File : Lw.Bytes) return Bytes_Access;

   function Snippet_Payload (File : Lw.Bytes) return Bytes_Access;

end Corpus_Images;
