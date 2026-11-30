with Ada.Containers.Indefinite_Vectors;

with Lw; use Lw;

package Corpus is

   package Path_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   type Bytes_Access is access Bytes;

   procedure Free (Item : in out Bytes_Access);

   type Span is record
      Found : Boolean;
      First : Offset;
      Last  : I64;
   end record;

   function Has_Vi_Extension (Path : String) return Boolean;
   function Is_Png (Data : Bytes) return Boolean;
   function Snippet_Vi (Png : Bytes) return Span;
   function Read (Path : String) return Bytes_Access;
   function Read_Vi (Path : String) return Bytes_Access;
   function List (Root : String; Snippets : Boolean) return Path_Vectors.Vector;

end Corpus;
