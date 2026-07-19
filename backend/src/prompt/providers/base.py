from abc import ABC, abstractmethod


class BaseProvider(ABC):

    @abstractmethod
    def complete(self, system: str, user: str) -> str:
        """Envia system + user prompt e retorna o texto bruto da resposta."""
        pass

    @property
    def name(self) -> str:
        return self.__class__.__name__